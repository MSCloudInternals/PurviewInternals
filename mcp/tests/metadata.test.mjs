import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { spawnSync } from "node:child_process";
import { join } from "node:path";
import { outputs } from "../dist/outputs.js";
import {
    page, filePlanRoutes, proxyMetadataRoutes, graphRoutes, connectorRoute, collectionRoutes, connectorPage,
    journaling, caseAdmins, aggregateRoutes, indicatorLimits, request, pwsh, marker, runHost, staged,
    withStdio, call, wireResponses, rejectWireResponses, malformed, invalidFlags, invalidCounts, roleRow,
} from "./host-fixture.mjs";

test("roles and device health reject explicit failures alongside valid data", () => {
    const failures = [
        { ResultStatus: "Failed" }, { ResultStatus: "PartialFailure" }, { ErrorMessage: "fake-secret" },
        { ResultStatus: "Success", ErrorData: { ErrorMessage: "fake-secret" } },
    ];
    const successes = ["Success", "ok", ""].map(ResultStatus => ({ ResultStatus, ErrorMessage: "", ErrorData: { ErrorMessage: null } }));
    for (const [op, route, envelope] of [
        ["list_role_definitions", "GetPurviewRoleDefinition", fields => [roleRow, { ...roleRow, ...fields }]],
        ["get_device_health", "GetPurviewDeviceCountLast7Day", fields => ({ Count: 42, ...fields })],
    ]) {
        rejectWireResponses(op, route, failures.map(envelope));
        for (const reply of wireResponses(op, route, successes.map(envelope))) assert.equal(reply.ok, true, op);
    }
});

test("device health accepts only integer tokens before floating-point rounding", () => {
    // Preserve the original numeric spelling through the sibling JSON transport.
    for (const token of ["1.0000000000000001", "-1e-400", "1.0", "1e0", "0", "1", "42"]) {
        const [reply] = runHost([request(1, "get_device_health", {})], {
            TEST_RAW_HTTP_JSON: JSON.stringify({ GetPurviewDeviceCountLast3Day: `{"Count":${token}}` }),
        });
        if (["0", "1", "42"].includes(token)) assert.equal(reply.data.last3DayCount, Number(token));
        else assert.deepEqual(reply, { id: "1", ok: false, error: "invalid_response" }, token);
    }
});

test("BOM-only identities fail outside the requested page and allow name fallbacks", () => {
    const blank = "\uFEFF";
    const mixed = " \t\uFEFF\u2003";
    rejectWireResponses("list_role_definitions", "GetPurviewRoleDefinition", [
        [roleRow, { ...roleRow, DisplayName: blank, RoleIdentifier: { RoleId: mixed } }],
    ]);
    for (const [op, route] of filePlanRoutes) {
        rejectWireResponses(op, route, [{ value: [{ Name: "First" }, { Name: mixed, Id: blank }] }]);
        const [reply] = wireResponses(op, route, [{ value: [{ Name: blank, DisplayName: mixed, UnrestrictedName: "Fallback" }] }]);
        assert.equal(reply.data[0].name, "Fallback");
    }
});

test("File Plan root arrays reject error elements even after a valid first page", () => {
    for (const [op, route] of filePlanRoutes) {
        const first = { Name: "First" };
        rejectWireResponses(op, route, [
            [first, { error: { message: "fake-secret" } }],
            [first, { Name: "Second", error: null }],
            [first, { Name: "Second", ErrorData: { ErrorMessage: "fake-secret" } }],
        ]);
    }
});

for (const [op, route, key] of proxyMetadataRoutes) {
    test(`${op} validates raw fields, bounded identities and off-page rows`, () => {
        const first = { Name: "First" };
        const fields = ["Id", "Name"];
        const rows = [...malformed, { Id: "\uFEFF", Name: " \t\uFEFF\u2003" }, { Name: " ".repeat(500) + "x" }];
        if (key === "value") {
            for (const field of ["CreatedDateTime", "LastModifiedDateTime"]) {
                for (const value of [[], ["2026-01-01T00:00:00Z"], {}, false, 1, "13:37", "12.5", "2026-02-29T00:00:00Z",
                    "2026-01-01T00:00:00+01:70", "2026-01-01T00:00:00-14:01"]) {
                    rows.push({ ...first, [field]: value });
                }
            }
        } else if (op === "list_protection_compliance_policies") {
            fields.push("DisplayName", "PolicyId", "PolicyGuid", "Mode");
            for (const flag of ["Enabled", "IsEnabled", "Disabled"]) {
                rows.push(...invalidFlags.map(value => ({ ...first, [flag]: value })));
            }
            rows.push({ ...first, Enabled: true, Disabled: true });
        } else {
            fields.push("DisplayName", "TagId", "TagName", "TagType", "Category");
        }
        rows.push(...fields.flatMap(field => [["x"], "[1]", {}, 1].map(value => ({ ...first, [field]: value }))));
        rejectWireResponses(op, route, [...malformed.slice(1), { value: [], ResultData: [] },
            ...[null, "[]", first, [null], [[first]]].map(value => ({ [key]: value })),
            ...rows.map(bad => ({ [key]: [first, bad] }))]);
        const [empty, bounded] = wireResponses(op, route, [{ [key]: [] }, { [key]: [{ Name: "x".repeat(501) }] }]);
        assert.deepEqual(empty.data, []);
        assert.equal(bounded.data[0].name.length, 500);
        if (key === "ResultData") {
            for (const reply of wireResponses(op, route, [[first], { value: [first] }])) assert.equal(reply.data[0].name, "First");
        }
    });
}

for (const [op, route] of proxyMetadataRoutes.filter(([, , key]) => key === "ResultData")) {
    test(`${op} accepts null ResultData only on a successful final no-content page`, () => {
        const empty = {
            DataType: route.slice(3), LastPage: true, TotalResultCount: -1, RecordCount: -1,
            ErrorData: {}, ResultData: null,
        };
        const valid = ["NoContent", 204, "nocontent"].map(ResultCode => ({ ...empty, ResultCode }));
        for (const reply of wireResponses(op, route, valid)) assert.deepEqual(reply.data, []);

        rejectWireResponses(op, route, [
            empty,
            ...[200, "204", "NoContent ", null, [204], ["NoContent"]].map(ResultCode => ({ ...empty, ResultCode })),
            ...valid.flatMap(page => [
                ...[undefined, false, "true", 1, [true]].map(LastPage => ({ ...page, LastPage })),
                { ...page, ErrorData: { ErrorMessage: "fake-secret" } }, { ...page, error: {} },
                { ...page, ResultStatus: "Failed" }, { ...page, ResultData: undefined }, { ...page, value: [] },
            ]),
        ]);
        // JSON.stringify would turn a floating-point 204.0 into an integer token.
        const [fraction] = runHost([request(1, op)], {
            TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: '{"LastPage":true,"ResultCode":204.0,"ResultData":null}' }),
        });
        assert.equal(fraction.error, "invalid_response");
    });

    test(`${op} rejects populated error details without a message on no-content pages`, () => {
        const pages = [204, "NoContent"].map(ResultCode => ({ ResultCode, LastPage: true, ResultData: null }));
        const template = { ErrorCode: null, ErrorType: null, ErrorMessage: null, Errors: [], InnerError: { Code: null } };
        const valid = pages.map(page => ({ ...page, ...template, ErrorData: template }));
        for (const reply of wireResponses(op, route, valid)) assert.deepEqual(reply.data, []);

        const failures = [
            { ErrorCode: "AccessDenied" }, { ErrorType: "Unauthorized" },
            { Errors: [null, { Code: "fake-secret" }] }, { InnerError: { Details: { Code: "fake-secret" } } },
            { ErrorDetails: "fake-secret" },
        ];
        rejectWireResponses(op, route, pages.flatMap(page => failures.flatMap(fields => [
            { ...page, ErrorData: fields }, { ...page, ErrorData: {}, ...fields },
        ])));
    });
}

for (const [op, route, key = "value"] of [...proxyMetadataRoutes, ...filePlanRoutes]) {
    test(`${op} rejects explicit failures in envelopes and array elements`, () => {
        const first = { Name: "First" };
        const failures = [{ error: null }, { error: {} }, { ErrorData: { ErrorMessage: "fake-secret" } },
            { ErrorMessage: "fake-secret" }, { ResultStatus: "Failed" }, { ResultStatus: "PartialFailure" }];
        rejectWireResponses(op, route, failures.flatMap(fields => [
            { [key]: [], ...fields }, { [key]: [first, { ...first, ...fields }] }, [first, { ...first, ...fields }],
        ]));
    });
}

for (const [op, route, label, path] of collectionRoutes) {
    test(`${op} validates bounded raw identities, error metadata and off-page rows`, () => {
        const wrap = path ? value => ({ value }) : connectorPage;
        const row = { id: "first" };
        const errors = [{ error: null }, { ErrorData: { ErrorCode: "fake-secret" } },
            { ErrorMessage: "fake-secret" }, { ResultStatus: "Failure" }, { InnerError: { code: 1 } }];
        const badRows = [...malformed, [row], ...errors.map(error => ({ ...row, ...error })),
            ...[" ", "\uFEFF", " ".repeat(499) + "\uFEFFx"].map(value => ({ id: value, [label]: value })),
            ...[["fake-secret"], "[1]", 1, false, {}].flatMap(value => [{ ...row, [label]: value }, { id: value, [label]: "name" }])];
        rejectWireResponses(op, route, [...malformed, [wrap([row])], ...[null, 1, "[]", row].map(wrap),
            ...errors.map(error => ({ ...wrap([]), ...error })), ...badRows.map(bad => wrap([row, bad]))]);
        const [error] = runHost([request(1, op)], { TEST_RAW_HTTP_JSON: JSON.stringify({
            [route]: JSON.stringify({ ...wrap([]), ErrorData: { details: [{ reason: "fake-secret" }] } }),
        }) });
        assert.equal(error.error, "invalid_response");
        const [empty, bounded] = wireResponses(op, route, [wrap([]), wrap([{ id: "\uFEFF", [label]: "x".repeat(501) }])]);
        assert.deepEqual(empty.data, path ? [] : { items: [], limitReached: false });
        const key = label === "displayName" ? "name" : label;
        const item = path ? bounded.data[0] : bounded.data.items[0];
        assert.equal(item[key], "x".repeat(500));
        for (const change of [{ [key]: null }, { [key]: "\uFEFF" }, { raw: row }]) {
            assert.equal(outputs[op].safeParse({ items: [{ ...item, ...change }], limitReached: true }).success, false);
        }
    });
}

test("SKU counts and MCAS totals reject coerced numbers, malformed units and non-boolean paging flags", () => {
    const [op, route] = graphRoutes[0];
    const sku = fields => ({ value: [{ id: "s", ...fields }] });
    rejectWireResponses(op, route, [
        ...invalidCounts.filter(n => n !== null).flatMap(n => [sku({ consumedUnits: n }), sku({ prepaidUnits: { enabled: n } })]),
        ...[1, [], [{ enabled: 1 }], "1"].map(prepaidUnits => sku({ prepaidUnits })),
    ]);
    const [valid] = wireResponses(op, route, [sku({ consumedUnits: Number.MAX_SAFE_INTEGER, prepaidUnits: { enabled: 0 } })]);
    assert.equal(valid.data[0].consumedUnits, Number.MAX_SAFE_INTEGER);
    assert.equal(valid.data[0].prepaidEnabledUnits, 0);
    const [connectors, connector] = connectorRoute;
    rejectWireResponses(connectors, connector, [{ data: [] }, { data: [], total: 0 }, { data: [], hasNext: false },
        ...invalidCounts.map(total => ({ ...connectorPage([]), total })),
        ...invalidFlags.map(hasNext => ({ ...connectorPage([]), hasNext }))]);
    for (const [operation, name, body] of [
        [op, route, '{"value":[{"id":"s","consumedUnits":1.0}]}'],
        [op, route, '{"value":[{"id":"s","prepaidUnits":{"enabled":1e2}}]}'],
        [connectors, connector, '{"data":[],"total":0.0,"hasNext":false}'],
    ]) {
        const [reply] = runHost([request(1, operation)], { TEST_RAW_HTTP_JSON: JSON.stringify({ [name]: body }) });
        assert.equal(reply.error, "invalid_response");
    }
});

test("MCAS rejects malformed connector scalars even outside the requested slice", () => {
    const [op, route] = connectorRoute;
    const invalid = [{ secret: "fake-secret" }, [], ["fake-secret"], 1.5, Number.MAX_SAFE_INTEGER + 1,
        Number.MIN_SAFE_INTEGER - 1, "", " ", "\uFEFF", " ".repeat(500) + "x", "[1]", "\uFEFF [1] "];
    rejectWireResponses(op, route, ["status", "appId"].flatMap(field => invalid.map(value =>
        connectorPage([{ id: "ok" }, { id: "bad", [field]: value }]))));
    const [float] = runHost([request(1, op)], { TEST_RAW_HTTP_JSON: JSON.stringify({
        [route]: '{"data":[{"id":"bad","status":1.0}],"hasNext":false,"total":1}',
    }) });
    assert.equal(float.error, "invalid_response");
    const valid = [null, true, false, 0, Number.MIN_SAFE_INTEGER, Number.MAX_SAFE_INTEGER, "Connected", "x".repeat(501)];
    const replies = wireResponses(op, route, valid.map(value => connectorPage([{ id: "ok", status: value, appId: value }])));
    replies.forEach(({ data }, index) => {
        const value = typeof valid[index] === "string" ? valid[index].slice(0, 500) : valid[index];
        assert.deepEqual(data.items[0], { id: "ok", name: null, status: value, appId: value });
    });
    for (const value of invalid) {
        const item = { ...replies[0].data.items[0], status: value };
        assert.equal(outputs[op].safeParse({ items: [item], limitReached: false }).success, false);
    }
});

test("MCAS limitReached reflects upstream hasNext and full local slices", async () => {
    const [op, route] = connectorRoute;
    const rows = connectorPage([{ id: "first" }, { id: "second" }]);
    const pages = [{ ...rows, hasNext: true }, { ...rows, hasNext: true }, rows, rows];
    await withStdio({ TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify(pages) }, async client => {
        for (const [args, ids, more] of [
            [{ page: 1, pageSize: 50 }, ["first", "second"], true],
            [{ limit: 50, offset: 1 }, ["second"], true],
            [{ limit: 50 }, ["first", "second"], false],
            [{ page: 2, pageSize: 1 }, ["second"], true],
        ]) {
            const reply = await call(client, "purview_" + op, args);
            assert.equal(reply.structuredContent.limitReached, more);
            assert.deepEqual(reply.structuredContent.items.map(item => item.id), ids);
        }
    });
});

test("MCAS empty data returns an empty MCP page", async () => {
    const [op, route] = connectorRoute;
    await withStdio({ TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([connectorPage([])]) }, async client => {
        const result = await call(client, "purview_" + op, page);
        assert.deepEqual(result.structuredContent, { items: [], limitReached: false });
    });
});

test("announcements and Conditional Access validate original timestamps and nullable flags", () => {
    for (const [op, route, fields] of [
        [...graphRoutes[2].slice(0, 2), ["startDateTime", "lastModifiedDateTime"]],
        [...graphRoutes[3].slice(0, 2), ["createdDateTime", "modifiedDateTime"]],
    ]) {
        const bad = [1, {}, [], "2026-01-01", "2026-02-29T12:00:00Z", "2026-01-01T00:00:00+01:70", "2026-01-01T00:00:00-14:01"];
        rejectWireResponses(op, route, fields.flatMap(field => bad.map(value => ({ value: [{ id: "x", [field]: value }] }))));
    }
    const [op, route] = graphRoutes[2];
    const message = isMajorChange => ({ value: [{ id: "x", isMajorChange }] });
    rejectWireResponses(op, route, invalidFlags.filter(flag => flag !== null).map(message));
    const flags = [true, false, null];
    assert.deepEqual(wireResponses(op, route, flags.map(message)).map(reply => reply.data[0].isMajorChange), flags);
});

for (const [op, route, , path] of graphRoutes) {
    test(`${op} rejects bad rows before requesting a continuation that would return 404`, () => {
        const next = "https://graph.microsoft.com/" + path + "?$skiptoken=fake-secret";
        const continuation = path.split("/").at(-1);
        const log = marker(op + "-bad-first-page");
        const first = { value: [{ id: "valid" }, { id: "\uFEFF" }], "@odata.nextLink": next };
        const [reply] = runHost([request(1, op, { limit: 1, offset: 2 })], {
            TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: JSON.stringify(first), [continuation]: "fake-secret" }),
            TEST_HTTP_ROUTE: continuation, TEST_HTTP_STATUS: "404", TEST_HTTP_MARKER: log,
        });
        assert.equal(reply.error, "invalid_response");
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), [route]);
    });

    test(`${op} validates Graph continuation pages and preserves HTTP status and session semantics`, () => {
        const link = "https://graph.microsoft.com/" + path + "?$skiptoken=fake-secret";
        const first = { value: [{ id: "first" }], "@odata.nextLink": link };
        rejectWireResponses(op, route, [[], [link], "https://example.test/fake-secret", 1].map(next => ({ ...first, "@odata.nextLink": next })));
        const [invalid] = runHost([request(1, op)], {
            TEST_WIRE_ROUTE: route, TEST_STATUS: "caught-404",
            TEST_WIRE_JSON: JSON.stringify([{ ...first, "@odata.nextLink": "fake-secret" }]),
        });
        assert.equal(invalid.error, "invalid_response");
        const continuation = path.split("/").at(-1);
        const args = op === "list_service_announcement_messages" ? { limit: 1, offset: 50 } : page;
        const reads = [request(1, op, args), request(2, op)];
        const raw = body => JSON.stringify({ [route]: JSON.stringify(first), [continuation]: body });
        for (const body of ['{"value":null,"value":[]}', '{"value":[],"ErrorData":{"ErrorCode":"fake-secret"}}',
            '{"value":[],"error":{"code":"fake-secret"}}']) {
            const [reply, next] = runHost(reads, { TEST_RAW_HTTP_JSON: raw(body) });
            assert.equal(reply.error, "invalid_response", body);
            assert.equal(next.ok, true);
        }
        for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
            const [reply, next] = runHost(reads, {
                TEST_RAW_HTTP_JSON: raw("fake-secret"), TEST_HTTP_ROUTE: continuation, TEST_HTTP_STATUS: status,
            });
            assert.equal(reply.error, code);
            if (status === "404") assert.equal(next.ok, true);
            else assert.equal(next.error, "not_connected");
        }
    });
}

test("announcement reads fetch only the requested 50-message windows", () => {
    const [op, route, , path] = graphRoutes[2];
    const first = { value: Array.from({ length: 50 }, (_, id) => ({ id: String(id) })),
        "@odata.nextLink": "https://graph.microsoft.com/" + path + "?$skiptoken=fake-secret" };
    for (const args of [page, { page: 2, pageSize: 50 }, { offset: 50, limit: 1 }]) {
        const [reply] = runHost([request(1, op, args)], {
            TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: JSON.stringify(first),
                messages: args === page ? "fake-secret" : '{"value":[{"id":"next"}]}' }),
        });
        assert.equal(reply.data[0].id, args === page ? "0" : "next");
    }
});

test("announcements follow empty and sparse pages until the window fills or the ten-page cap applies", () => {
    const [op, route, , path] = graphRoutes[2];
    const body = (count, index) => JSON.stringify({
        value: Array.from({ length: count }, (_, row) => ({ id: `${index}-${row}` })),
        "@odata.nextLink": `https://graph.microsoft.com/${path}?$skiptoken=${index + 1}`,
    });
    for (const [sizes, args, expected] of [
        [[0, 1], page, ["1-0"]],
        [[1, 1], { limit: 1, offset: 1 }, ["1-0"]],
        [[49, 1], { page: 1, pageSize: 50 }, [...Array.from({ length: 49 }, (_, i) => `0-${i}`), "1-0"]],
        [[1, 0, 49, 1], { limit: 2, offset: 49 }, ["2-48", "3-0"]],
        [Array(10).fill(0), page, []],
    ]) {
        const [first, ...messages] = sizes.map(body);
        const log = marker("sparse-" + sizes.join("-"));
        const [reply] = runHost([request(1, op, args)], {
            TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: first, messages }), TEST_HTTP_MARKER: log,
        });
        assert.equal(reply.ok, true);
        assert.deepEqual(reply.data.map(item => item.id), expected);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), [route, ...messages.map(() => "messages")]);
    }
});

const failedMetadata = [
    { error: null }, { error: {} }, { ResultStatus: "PartialFailure" }, { ErrorMessage: "fake-secret" },
    { ErrorData: { Code: "fake-secret" } }, { InnerError: { details: ["fake-secret"] } },
    { ResultCode: 403 }, { ResultCode: "InternalServerError" },
];

for (const [op, route, data] of [
    [...journaling, { value: [{ VoicemailJournalingEnabled: false }] }],
    [...caseAdmins, { value: [{ Id: "a1" }] }],
    ...aggregateRoutes.map(([op, route, field]) => [op, route, { [field]: [{}] }]),
    [...indicatorLimits, {}],
]) {
    test(op + " validates ResultCode independently of HTTP success", () => {
        const invalid = [199, 300, 400, 403, 500, "InternalServerError", "403", "201", "OK ", "Success\n", "", false, [200], {}];
        const valid = [null, 200, 204, 201, 299, "OK", "success", "NoContent", "nOcOnTeNt", "200", "204"];
        // Preserve the floating-point token through the real transport.
        const failures = invalid.map(ResultCode => JSON.stringify({ ...data, ResultCode }));
        failures.push(JSON.stringify({ ...data, ResultCode: 200 }).replace('"ResultCode":200', '"ResultCode":200.0'));
        const bodies = [...failures, ...valid.map(ResultCode => JSON.stringify({ ...data, ResultCode }))];
        const args = op === caseAdmins[0] ? page : {};
        const replies = runHost(bodies.map((_, i) => request(i + 1, op, args)), {
            TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: bodies }),
        });
        replies.forEach((reply, i) => {
            if (i < failures.length) assert.equal(reply.error, "invalid_response", bodies[i]);
            else assert.equal(reply.ok, true, bodies[i]);
        });
    });
}

test("journaling validates the singleton and emits only flags", () => {
    const row = { VoicemailJournalingEnabled: true };
    rejectWireResponses(...journaling, [
        ...malformed, { value: [] }, { value: row }, { value: [row, row] }, [row, row], [null],
        { VoicemailJournalingEnabled: "false" }, { VoicemailJournalingEnabled: [false] },
        ...[false, 1, {}, []].map(JournalingReportNdrTo => ({ ...row, JournalingReportNdrTo })),
        ...failedMetadata.flatMap(fields => [{ ...fields, value: [row] }, [{ ...row, ...fields }]]),
    ]);
    const replies = wireResponses(...journaling, [
        ...["", "<>", " \uFEFF<> ", "\uFEFF ", null].map(JournalingReportNdrTo => ({ ...row, JournalingReportNdrTo })),
        [{ JournalingReportNdrTo: "fake-secret@example.test", Domain: "fake-secret" }],
    ]);
    for (const reply of replies.slice(0, -1)) {
        assert.deepEqual(reply.data, { voicemailJournalingEnabled: true, journalingReportNdrToConfigured: false });
    }
    assert.deepEqual(replies.at(-1).data, { voicemailJournalingEnabled: null, journalingReportNdrToConfigured: true });
});

test("case admins validate every row and suppress addresses even beyond the output bound", async () => {
    const first = { Id: "a1" };
    rejectWireResponses(...caseAdmins, [
        null, false, {}, "x", { value: null }, { value: first }, [first, null], [first, []],
        [first, { UserPrincipalName: " \uFEFF " }], [first, { Id: "\uFEFF" }],
        [first, { Id: "a2", RoleName: '\uFEFF{"member":"fake-secret"}' }], [first, { Id: "a2", Type: " \uFEFF[1]" }],
        ...["RoleName", "Type", "RoleType", "User", "UserId", "DisplayName", "Identity", "AdminId", "UserPrincipalName",
            "PrimarySmtpAddress"].flatMap(key => [[], ["fake-secret"], {}].map(value => [first, { Id: "a2", [key]: value }])),
        ...failedMetadata.flatMap(fields => [{ ...fields, value: [] }, [first, { Id: "a2", ...fields }],
            { value: [first, { Id: "a2", ...fields }] }]),
    ]);
    const email = "fake-secret@example.test";
    const redacted = { id: null, roleName: null, type: null };
    const [reply] = wireResponses(...caseAdmins, [[{
        Id: email, RoleName: "a".repeat(501) + email, Type: email, User: email, Members: [email],
    }]]);
    assert.deepEqual(reply.data, [redacted]);
    for (const field of Object.keys(redacted)) {
        assert.equal(outputs[caseAdmins[0]].safeParse({ items: [{ ...redacted, [field]: email }], limitReached: true }).success, false);
    }
    await withStdio({ TEST_RAW_HTTP_JSON: JSON.stringify({ [caseAdmins[1]]: ["[]", '{"value":[]}'] }) }, async client => {
        for (const args of [page, { limit: 1 }]) {
            const result = await call(client, "purview_" + caseAdmins[0], args);
            assert.deepEqual(result.structuredContent, { items: [], limitReached: false });
        }
    });
});

test("case admins suppress URL-encoded addresses in both pagination modes and reject them in the schema", async () => {
    const redacted = { id: null, roleName: null, type: null };
    const separators = ["%40", "%2540", "%25%34%30", "%EF%BC%A0", "%ef%b9%ab", "%25EF%25BC%25A0", "%2525252540"];
    const rows = separators.map((separator, i) => {
        const address = "person" + i + separator + "example.test";
        for (const field of Object.keys(redacted)) {
            const item = { ...redacted, [field]: address };
            assert.equal(outputs[caseAdmins[0]].safeParse({ items: [item], limitReached: true }).success, false, field + separator);
        }
        return { Id: address, RoleName: address, Type: address, UserPrincipalName: "person" + i + "@example.test" };
    });
    rows.push({ Id: "a".repeat(501) + "%40example.test", RoleName: "Case%20Admin", Type: "User" });
    const body = JSON.stringify(rows);
    await withStdio({ TEST_RAW_HTTP_JSON: JSON.stringify({ [caseAdmins[1]]: [body, body] }) }, async client => {
        for (const args of [{ page: 1, pageSize: 10 }, { offset: 0, limit: 10 }]) {
            const result = await call(client, "purview_" + caseAdmins[0], args);
            assert.deepEqual(result.structuredContent, {
                items: [...separators.map(() => redacted), { id: null, roleName: "Case%20Admin", type: "User" }],
                limitReached: false,
            });
            assert.doesNotMatch(JSON.stringify(result), /person|example\.test/);
        }
    });
});

for (const [op, route, field] of aggregateRoutes) {
    test(op + " validates object entries and omits all aggregate contents", () => {
        rejectWireResponses(op, route, [
            ...malformed, [{ [field]: [] }], ...[1, false, null, {}, "x"].map(value => ({ [field]: value })),
            ...[null, [], "x", 1, false, ...failedMetadata].map(value => ({ [field]: [{}, value] })),
            ...failedMetadata.map(fields => ({ ...fields, [field]: [] })),
        ]);
        const replies = wireResponses(op, route, [[], [{ Agent: "fake-secret", File: "fake-secret", User: "fake-secret" }]]
            .map(entries => ({ [field]: entries, TenantId: "fake-secret" })));
        replies.forEach((reply, aggregateCount) => assert.deepEqual(reply.data, { aggregateCount }));
    });
}

test("indicator limits distinguish missing fields from malformed values and exact numeric tokens", () => {
    rejectWireResponses(...indicatorLimits, [
        [], [{}], null, "x", false, 1, ...failedMetadata,
        ...[[], "x", 1, false, ...failedMetadata].map(variantLimits => ({ variantLimits })),
    ]);
    const empty = { variantOverallLimit: null, variantPerIndicatorLimit: null };
    const replies = wireResponses(...indicatorLimits, [
        {}, { variantLimits: null }, { variantLimits: {} }, { variantLimits: { overallDefLimit: null } },
        { variantLimits: { maxDefLimitPerIndicator: 0 }, TenantId: "fake-secret" },
    ]);
    for (const reply of replies.slice(0, -1)) assert.deepEqual(reply.data, empty);
    assert.deepEqual(replies.at(-1).data, { ...empty, variantPerIndicatorLimit: 0 });
    const tokens = ["1.0", "1.0000000000000001", "1e0", "-1e-400", "-1", '"1"', "true", "[1]", "{}"];
    const bodies = ["overallDefLimit", "maxDefLimitPerIndicator"].flatMap(field =>
        tokens.map(token => '{"variantLimits":{"' + field + '":' + token + '}}'));
    const bad = runHost(bodies.map((_, i) => request(i + 1, indicatorLimits[0], {})), {
        TEST_RAW_HTTP_JSON: JSON.stringify({ [indicatorLimits[1]]: bodies }),
    });
    bad.forEach((reply, index) => assert.equal(reply.error, "invalid_response", bodies[index]));
});

test("aggregate summaries reject missing, coerced or inconsistent getter counts", () => {
    const result = spawnSync(pwsh, ["-NoProfile", "-NonInteractive", "-Command", `
        $ErrorActionPreference = 'Stop'
        . (Join-Path $env:TEST_BRIDGE_DIRECTORY Operations.ps1)
        $rejected = 0
        foreach ($route in (ConvertFrom-Json $env:TEST_AGGREGATE_ROUTES)) {
            $raw = [pscustomobject]@{ ($route[2]) = @([pscustomobject]@{}) }
            foreach ($count in $null, -1, 0, 2, '1', 1.0) {
                $record = @{ Raw = $raw }
                if ($null -ne $count) { $record.Count = $count }
                try {
                    ConvertTo-SettingsSummary $route[0] ([pscustomobject]$record)
                    throw 'Accepted an invalid aggregate count'
                } catch {
                    if ($_.Exception.Message -cne 'invalid_response') { throw }
                    $rejected++
                }
            }
        }
        Write-Output $rejected
    `], {
        encoding: "utf8", timeout: 15_000,
        env: { ...process.env, TEST_BRIDGE_DIRECTORY: join(staged, "bridge"), TEST_AGGREGATE_ROUTES: JSON.stringify(aggregateRoutes) },
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(Number(result.stdout), aggregateRoutes.length * 6);
});

test("policy windows distinguish upstream truncation from full local pages", () => {
    for (const [op, route, size] of [
        ["list_insider_risk_policies", "GetInsiderRiskPolicy", 200],
        ["list_communication_compliance_policies", "GetCommunicationCompliancePolicy", 25],
    ]) {
        const rows = Array.from({ length: size }, (_, id) => ({ Name: "Policy " + id }));
        const wire = more => size === 200
            ? { ResultData: rows, LastPage: !more, TotalResultCount: more ? 213 : size }
            : { value: rows, "@odata.nextLink": more ? "fake-secret" : null };
        const replies = runHost([1, 2, 3, 4].map(id =>
            request(id, op, { page: id % 2 ? 1 : size / 25 + 1, pageSize: 25 })), {
            TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([true, true, false, false].map(wire)),
        });
        for (const [index, reply] of replies.entries()) {
            assert.equal(reply.ok, true, JSON.stringify(reply.error));
            assert.equal(reply.data.items.length, index % 2 ? 0 : 25);
            assert.equal(reply.data.upstreamTruncated, index < 2);
            assert.equal(reply.data.limitReached, index !== 3);
            assert.ok(outputs[op].safeParse(reply.data).success);
        }
    }
});

test("real list getters distinguish failed envelopes from empty inventories", () => {
    for (const [op, route] of [
        ["list_alert_policies", "GetProtectionAlert"],
        ["list_adaptive_scopes", "GetPurviewAdaptiveScope"],
        ["list_information_barrier_policies", "GetPurviewInformationBarrierPolicy"],
        ["list_information_barrier_segments", "GetPurviewInformationBarrierSegment"],
    ]) {
        const failure = { ErrorData: { ErrorMessage: "fake-secret" } };
        const [empty, failed, mixed] = runHost([1, 2, 3].map(id => request(id, op, page)), {
            TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([
                { ResultData: [], ErrorData: { ErrorMessage: null } }, failure, { ...failure, ResultData: [{ Name: "Pilot" }] },
            ]),
        });
        assert.deepEqual(empty.data, []);
        assert.equal(failed.ok, false);
        assert.equal(mixed.ok, false);
    }
});

test("summary errors are rejected and alert flags retain unknown values", () => {
    for (const envelope of [{ ErrorData: { ErrorMessage: "fake-secret" } }, { ResultCode: 500 }]) {
        const failure = JSON.stringify(envelope);
        for (const reply of runHost([request(1, "get_tenant_context", {}), request(2, "get_insider_risk_onboarding_checklist", {})],
            { TEST_TENANT_CONTEXT_JSON: failure, TEST_OBJECT_JSON: failure })) assert.equal(reply.error, "invalid_response");
    }
    const [result] = runHost([request(1, "list_alert_policies", { page: 1, pageSize: 10 })], {
        TEST_WIRE_ROUTE: "GetProtectionAlert",
        TEST_WIRE_JSON: JSON.stringify([{ ResultData: [undefined, "invalid", true, false, "true", "false"].map(
            Disabled => ({ Name: "Pilot", Disabled })) }]),
    });
    assert.deepEqual(result.data.map(row => row.enabled), [null, null, false, true, false, true]);
});

test("sensitive type literal filter uses the displayed nonblank name", () => {
    const [result] = runHost([request(1, "list_sensitive_information_types", { page: 1, pageSize: 10, nameContains: "[A]*" })], {
        TEST_WIRE_ROUTE: "GetDlpSensitiveInformationType",
        TEST_WIRE_JSON: JSON.stringify([{ ResultData: [null, "", " ", "Other"].map(
            DisplayName => ({ DisplayName, Name: "Type [a]*" })) }]),
    });
    assert.deepEqual(result.data.map(row => row.name), Array(3).fill("Type [a]*"));
});

test("malformed device pages map to invalid_response", () => {
    const [reply] = runHost([request(1, "list_devices", page)], {
        TEST_WIRE_ROUTE: "GetPurviewDevice", TEST_WIRE_JSON: JSON.stringify([{ value: "bad" }]),
    });
    assert.equal(reply.error, "invalid_response");
});
