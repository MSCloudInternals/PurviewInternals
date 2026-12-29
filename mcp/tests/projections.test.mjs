import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { outputs } from "../dist/outputs.js";
import {
    page, filePlanRoutes, caseAdmins, postureSummaries, metadataLists, wave21Lists, wave21Summaries,
    wave16Lists, wave16Status, request, marker, runHost, withStdio, call, wireResponses,
    rejectWireResponses, malformed, invalidFlags, invalidCounts, roleRow,
} from "./host-fixture.mjs";

test("new collection tools project wire metadata and preserve pagination and identifier fallbacks", async () => {
    const firstItems = [
        { id: "template-1", name: "Regulation template", category: "Privacy", certification: "Example", isPremium: false },
        { id: "schema-1", name: "Example schema", description: "d".repeat(500), dataStoreName: "directory",
            created: "2026-12-01T12:00:00.0000000+00:00", modified: "2026-12-02T12:00:00.0000000+00:00" },
        { id: "role-1", displayName: "Case Management", roleName: "CaseManagement", roleType: "RBACRole", roleGroupCount: 1 },
    ];
    const secondItems = [
        { id: "template-2", name: "Second template", category: null, certification: null, isPremium: null },
        { id: "schema-2", name: null, description: null, dataStoreName: null, created: null,
            modified: "2026-12-03T12:00:00.0000000+00:00" },
        { id: "role-2", displayName: null, roleName: null, roleType: null, roleGroupCount: null },
    ];
    await withStdio({}, async client => {
        for (const [index, operation] of wave16Lists.entries()) {
            const name = `purview_${operation}`;
            for (const [pageNumber, item] of [[1, firstItems[index]], [2, secondItems[index]]]) {
                const reply = await call(client, name, { page: pageNumber, pageSize: 1 });
                assert.deepEqual(reply.structuredContent, { items: [item], limitReached: true }, name);
            }
            const empty = await call(client, name, { page: 10, pageSize: 50 });
            assert.deepEqual(empty.structuredContent, { items: [], limitReached: false }, name);
        }
    });
});

test("new status tools reject array fields before module casts can hide them", async () => {
    const raw = {
        Id: ["fake-secret"], IsMaintenanceMode: [false], ShouldRedirectToCcs: [true],
        isComplianceOnboarded: [true], isMdatpOnboarded: [false], complianceAlertsSharing: [false],
        supportedMachinesCount: [14], totalMachinesCount: [125],
    };
    const env = { TEST_STATUS_RECORD_JSON: JSON.stringify({
        Id: "cast-id", IsMaintenanceMode: true, ShouldRedirectToCcs: true,
        IsComplianceOnboarded: true, IsMdatpOnboarded: true, IsComplianceAlertsSharing: true,
        SupportedMachineCount: 14, TotalMachineCount: 125, Raw: raw,
    }) };
    await withStdio(env, async client => {
        for (const operation of wave16Status) {
            const result = await call(client, `purview_${operation}`, {});
            const fields = Object.keys(outputs[operation].shape.items.shape);
            assert.deepEqual(result.structuredContent, { items: Object.fromEntries(fields.map(key => [key, null])) });
        }
    });
});

test("new status tools reject scalar responses and scalars wrapped by the module", async () => {
    for (const value of ["fake-secret", false, 42, null, { Raw: "fake-secret" }, { Raw: false }, { Raw: 42 }, { Raw: null }]) {
        const responses = runHost(wave16Status.map((operation, index) => request(index + 1, operation, {})), {
            TEST_STATUS_RECORD_JSON: JSON.stringify(value),
        });
        assert.deepEqual(responses.map(reply => reply.error), ["invalid_response", "invalid_response"]);
    }
    await withStdio({ TEST_STATUS_RECORD_JSON: "42" }, async client => {
        for (const operation of wave16Status) {
            const result = await call(client, `purview_${operation}`, {});
            assert.equal(result.isError, true);
            assert.deepEqual(result.content, [{ type: "text", text: "invalid_response" }]);
        }
    });
});

test("Insider Risk projects malformed counts and singular fallbacks through the real getter", () => {
    const samples = [
        [{ supportedMachinesCount: [14], totalMachinesCount: "invalid" }, [null, null]],
        [{ supportedMachinesCount: 2147483648, totalMachinesCount: "9007199254740992" }, [2147483648, null]],
        [{ supportedMachinesCount: [14], supportedMachineCount: "15", totalMachinesCount: "invalid",
            totalMachineCount: 125 }, [15, 125]],
        [{ supportedMachineCount: 0, totalMachineCount: 42 }, [0, 42]],
        [{ supportedMachinesCount: 1.5, totalMachinesCount: true }, [null, null]],
    ];
    for (const [wire, [supported, total]] of samples) {
        const [reply] = runHost([request(1, "get_insider_risk_tenant_status", {})], {
            TEST_ROUTE_RESPONSE_JSON: JSON.stringify({ ...wire, isComplianceOnboarded: true }),
        });
        assert.deepEqual(reply.data, {
            isComplianceOnboarded: true, isMdatpOnboarded: null, complianceAlertsSharing: null,
            supportedMachinesCount: supported, totalMachinesCount: total,
        });
    }
});

test("eDiscovery counts only role group records from normalized or raw group collections", () => {
    const operation = "list_ediscovery_role_mappings";
    const groups = [{}, { roleGroups: null }, { roleGroups: [null] }, { roleGroups: [] },
        { roleGroups: [{ roleId: "group-1", members: ["fake-secret"] }, null] }];
    const expected = [0, 0, 0, 0, 1];
    const args = { page: 1, pageSize: 10 };
    const [normalized] = runHost([request(1, operation, args)], {
        TEST_ROUTE_RESPONSE_JSON: JSON.stringify(groups.map((fields, index) => ({
            ...fields, displayName: `Mapping ${index}`, roleIdentifier: { roleId: `role-${index}` },
        }))),
    });
    assert.deepEqual(normalized.data.map(item => item.roleGroupCount), expected);

    const [raw] = runHost([request(1, operation, args)], {
        TEST_ROLE_MAPPING_JSON: JSON.stringify([...groups, { roleGroups: "invalid" }, { roleGroups: { roleId: "scalar" } }]
            .map((fields, index) => ({ Id: `role-${index}`, RoleGroupCount: 99, RoleGroups: [{ roleId: "stale" }], Raw: fields }))),
    });
    assert.deepEqual(raw.data.map(item => item.roleGroupCount), [...expected, null, null]);
});

test("both status tools reject empty arrays through the real getters and with Raw preserved", async () => {
    for (const value of [[], { Raw: [] }]) {
        const replies = runHost(wave16Status.map((operation, index) => request(index + 1, operation, {})), {
            TEST_STATUS_RECORD_JSON: JSON.stringify(value),
        });
        assert.deepEqual(replies.map(reply => reply.error), ["invalid_response", "invalid_response"]);
    }
    await withStdio({ TEST_ROUTE_RESPONSE_JSON: "[]" }, async client => {
        for (const operation of wave16Status) {
            const result = await call(client, `purview_${operation}`, {});
            assert.equal(result.isError, true);
            assert.deepEqual(result.content, [{ type: "text", text: "invalid_response" }]);
        }
    });
});

test("Wave 14B exact filters accept strings at their UTF-16 limits", async () => {
    await withStdio({}, async client => {
        const longName = "😀".repeat(80);
        for (const [operation, filters] of [
            ["list_case_hold_rules", { policy: longName }],
            ["list_compliance_manager_assessments", { regulationName: longName, groupName: longName }],
            ["list_compliance_manager_improvement_actions", { serviceName: longName, actionStatus: "😀".repeat(32) }],
            ["list_management_role_assignments", { role: longName }],
        ]) {
            const reply = await call(client, `purview_${operation}`, { ...page, ...filters });
            assert.deepEqual(reply.structuredContent, { items: [], limitReached: false }, operation);
        }
    });
});

test("Compliance Manager filters before paging and projects bounded, typed fields", async () => {
    await withStdio({}, async client => {
        const assessmentArgs = { ...page, regulationName: "standard", groupName: "research" };
        const first = await call(client, "purview_list_compliance_manager_assessments", assessmentArgs);
        assert.deepEqual(first.structuredContent.items, [{
            name: "Pilot", groupName: "Research", groupId: "group-id", productName: "Microsoft 365",
            regulationName: "Standard", regulationId: "regulation-id", templateId: "template-id",
        }]);
        const second = await call(client, "purview_list_compliance_manager_assessments", { ...assessmentArgs, page: 2 });
        assert.equal(second.structuredContent.items[0].name, "Second assessment");
        assert.equal(second.structuredContent.items[0].productName, null);

        const actions = await call(client, "purview_list_compliance_manager_improvement_actions", {
            ...page, pageSize: 10, serviceName: "exchange", actionStatus: "open",
        });
        assert.doesNotMatch(JSON.stringify(actions), /AssignedTo|private-assignee/i);
        assert.deepEqual(actions.structuredContent.items[0], {
            id: "action-1", title: "Pilot", serviceName: "Exchange", actionStatus: "Open", score: 2.5, maxScore: 10,
        });
        assert.deepEqual(actions.structuredContent.items.map(({ id, score, maxScore }) => [id, score, maxScore]),
            [["action-1", 2.5, 10], ["action-2", null, null], ["action-3", null, null], ["action-4", null, null]]);
    });

    const [malformed] = runHost([request(1, "list_compliance_manager_assessments")], { TEST_DATA: "malformed" });
    assert.deepEqual(malformed, { id: "1", ok: false, error: "invalid_response" });
});

test("management role assignment filtering and policy collection counts preserve safe projections", async () => {
    await withStdio({}, async client => {
        const assignments = await call(client, "purview_list_management_role_assignments", { ...page, pageSize: 5, role: "audit" });
        assert.deepEqual(assignments.structuredContent.items, [{
            role: "Audit", roleAssigneeType: "User", assignmentMethod: "Direct", enabled: false,
        }]);
        assert.doesNotMatch(JSON.stringify(assignments), /private-assignee|Private Assignee|RoleAssigneeName/i);

        const policies = await call(client, "purview_list_role_assignment_policies", { ...page, pageSize: 10 });
        assert.deepEqual(policies.structuredContent.items[0], {
            id: "policy-1", name: "Default policy", isDefault: true, description: "d".repeat(500), assignedRoleCount: 2,
        });
        assert.deepEqual(policies.structuredContent.items.slice(1, 8).map(({ name, assignedRoleCount }) => [name, assignedRoleCount]), [
            ["Null roles", 0], ["Empty roles", 0], ["Missing roles", null], ["Boolean roles", null],
            ["Numeric roles", null], ["String roles", null], ["Object roles", null],
        ]);
    });
});

test("single-field text projections reject array-valued identities", () => {
    const assessments = "list_compliance_manager_assessments";
    const actions = "list_compliance_manager_improvement_actions";
    const [assessmentPage, malformedAssessment, actionPage, malformedAction, malformedAssignment] = runHost([
        request(1, assessments, { page: 1, pageSize: 2 }),
        request(2, assessments, { page: 3, pageSize: 1 }),
        request(3, actions, { page: 1, pageSize: 2 }),
        request(4, actions, { page: 3, pageSize: 1 }),
        request(5, "list_management_role_assignments"),
    ], { TEST_DATA: "array-identities" });
    assert.deepEqual(assessmentPage.data.map(({ name, templateId }) => [name, templateId]),
        [[null, "template-id"], ["Assessment name", null]]);
    assert.deepEqual(actionPage.data.map(({ id, title }) => [id, title]),
        [[null, "Action title"], ["action-id", null]]);
    for (const reply of [malformedAssessment, malformedAction, malformedAssignment]) {
        assert.equal(reply.ok, false);
        assert.equal(reply.error, "invalid_response");
    }
});

test("role assignment policies and case hold rules fall back to Id and ImmutableId", async () => {
    await withStdio({}, async client => {
        const policies = await call(client, "purview_list_role_assignment_policies", { ...page, pageSize: 10 });
        assert.deepEqual(policies.structuredContent.items.slice(8).map(({ id, name }) => [id, name]),
            [["policy-id-only", null], ["policy-immutable-id-only", null]]);

        const rules = await call(client, "purview_list_case_hold_rules", { ...page, pageSize: 10 });
        assert.deepEqual(rules.structuredContent.items.slice(5, 7).map(({ id, name, policy }) => [id, name, policy]),
            [["rule-id-only", null, null], ["rule-immutable-id-only", null, null]]);
    });
});

test("case hold rules normalize structured and blank candidates before falling back", async () => {
    await withStdio({}, async client => {
        const result = await call(client, "purview_list_case_hold_rules", { ...page, policy: "structured-fallback" });
        assert.deepEqual(result.structuredContent.items, [{
            id: "case-rule-id", name: "Case rule", policy: "structured-fallback", enabled: false, disabled: true,
        }]);
        const partial = await call(client, "purview_list_case_hold_rules", { ...page, policy: "policy-id" });
        assert.equal(partial.structuredContent.items[0].disabled, true);
    });
});

test("mail flow and device lists preserve bounded scalars and fall back to Id and ImmutableId", async () => {
    const expected = {
        list_transport_rules: [
            { id: "transport-id", name: null, state: "Disabled", mode: "Enforce", priority: null, description: null },
            { id: "transport-immutable-id", name: null, state: "Enabled", mode: "Audit", priority: null, description: null },
            { id: "transport-rule", name: "Mail flow rule", state: "Enabled", mode: "Enforce", priority: 2,
                description: "d".repeat(500) },
        ],
        list_accepted_domains: [
            { id: "accepted-id", name: "Accepted domain", domainName: "example.test", domainType: "Authoritative", default: true },
            { id: "accepted-immutable-id", name: null, domainName: null, domainType: null, default: null },
        ],
        list_remote_domains: [
            { id: "remote-id", name: "Remote domain", domainName: "remote.example.test",
                autoForwardEnabled: false, autoReplyEnabled: true },
            { id: "remote-immutable-id", name: null, domainName: null, autoForwardEnabled: null, autoReplyEnabled: null },
        ],
        list_device_tenant_policies: [
            { id: "device-id", name: "Device policy", enabled: false, mode: "Enable", comment: "Managed devices" },
            { id: "device-immutable-id", name: null, enabled: null, mode: null, comment: null },
        ],
    };
    await withStdio({}, async client => {
        for (const [op, items] of Object.entries(expected)) {
            const reply = await call(client, `purview_${op}`, { ...page, pageSize: items.length });
            assert.deepEqual(reply.structuredContent, { items, limitReached: true });
        }
    });
    await withStdio({ TEST_DATA: "empty" }, async client => {
        const reply = await call(client, "purview_list_device_tenant_policies", page);
        assert.deepEqual(reply.structuredContent, { items: [], limitReached: false });
    });
});

test("organization config rejects decoded scalars and bounds the fields of valid objects", async () => {
    for (const value of ["garbage", 123, false, null]) {
        await withStdio({ TEST_ORGANIZATION_CONFIG_JSON: JSON.stringify(value) }, async client => {
            const reply = await call(client, "purview_get_organization_config", {});
            assert.equal(reply.isError, true);
            assert.deepEqual(reply.content, [{ type: "text", text: "invalid_response" }]);
            assert.equal(reply.structuredContent, undefined);
        });
    }
    const record = {
        Name: ["fake-secret"], DisplayName: "😀".repeat(251), AuditDisabled: [false],
        OAuth2ClientProfileEnabled: { Value: true }, MailTipsAllTipsEnabled: false,
        DefaultPublicFolderAgeLimit: ["30.00:00:00"], InternalList: ["fake-secret"],
    };
    await withStdio({ TEST_ORGANIZATION_CONFIG_JSON: JSON.stringify(record) }, async client => {
        const reply = await call(client, "purview_get_organization_config", {});
        assert.deepEqual(reply.structuredContent, {
            items: {
                name: null, displayName: "😀".repeat(250), auditDisabled: null, oauth2ClientProfileEnabled: null,
                mailTipsAllTipsEnabled: false, defaultPublicFolderAgeLimit: null,
            },
        });
    });
});

test("transport rule filters match the PowerShell UTF-16 bounds and apply before pagination", async () => {
    const op = "list_transport_rules";
    const boundary = "😀".repeat(32);
    const valid = [
        [{ ...page, state: "x", mode: "x" }, "minimum"],
        [{ ...page, state: boundary }, "boundary"],
        [{ ...page, mode: boundary }, "boundary"],
        [{ ...page, state: "enabled", mode: "enforce" }, "transport-rule"],
        [{ ...page, page: 2, state: "Enabled" }, "transport-rule"],
    ];
    const invalid = ["state", "mode"].flatMap(filter =>
        ["", "a".repeat(65), boundary + "a", ["x"], null, 1].map(value => ({ ...page, [filter]: value })));
    invalid.push({ ...page, State: "x" }, { ...page, Mode: "x" });
    const inputs = [...valid.map(([args]) => args), ...invalid];
    const hostReplies = runHost(inputs.map((args, index) => request(index + 1, op, args)));
    for (const [index, [, id]] of valid.entries()) {
        assert.equal(hostReplies[index].data[0].id, id);
    }
    assert.deepEqual(hostReplies.slice(valid.length).map(reply => reply.error), invalid.map(() => "invalid_arguments"));

    await withStdio({}, async client => {
        for (const [args, id] of valid) {
            const reply = await call(client, `purview_${op}`, args);
            assert.equal(reply.structuredContent.items[0].id, id);
            if (id === "boundary") assert.deepEqual(reply.structuredContent.items[0], {
                id, name: null, state: boundary, mode: boundary, priority: null, description: null,
            });
        }
        for (const args of invalid) {
            const reply = await call(client, `purview_${op}`, args);
            assert.equal(reply.isError, true);
            assert.deepEqual(reply.content, [{ type: "text", text: "invalid_arguments" }]);
        }
    });
});

test("checklist and overview reject non-objects and ignore array-valued scalars", () => {
    const requests = ["get_insider_risk_onboarding_checklist", "get_data_security_overview"]
        .map((op, index) => request(index + 1, op, {}));
    for (const value of [[], 1, false, "text", null]) {
        for (const reply of runHost(requests, { TEST_OBJECT_JSON: JSON.stringify(value) })) {
            assert.equal(reply.error, "invalid_response");
        }
    }
    const replies = runHost(requests, { TEST_OBJECT_JSON: JSON.stringify({
        Id: ["fake-secret"], Version: [1], Completed: [true], ReviewUsersStatus: ["fake-secret"],
        AssignRolesToTeamStatus: ["fake-secret"], TotalNotProtectedItemCount: [3], Clouds: "fake-secret",
    }) });
    assert.ok(Object.values(replies[0].data).every(value => value === null));
    assert.equal(replies[1].error, "invalid_response");
});

test("PowerShell budgets escaped text and structured content for a 50-item frame", async () => {
    const args = { page: 1, pageSize: 50 };
    const op = "list_dlp_policies";
    const accepted = { TEST_QUOTE_COUNT: "282" };
    const [near] = runHost([request(1, op, args)], accepted);
    assert.equal(near.data.length, 50);
    await withStdio(accepted, async client => {
        const result = await call(client, "purview_" + op, args);
        assert.deepEqual(result.structuredContent, { items: near.data, limitReached: true });
        assert.deepEqual(JSON.parse(result.content[0].text), result.structuredContent);
        const bytes = Buffer.byteLength(JSON.stringify({ jsonrpc: "2.0", id: 1, result })) + 1;
        assert.ok(bytes > 250 * 1024 && bytes <= 256 * 1024, String(bytes));
    });
    const [large, small] = runHost([request(1, op, args), request(2, op, page)], { TEST_QUOTE_COUNT: "287" });
    assert.equal(large.error, "invalid_response");
    assert.equal(small.data.length, 1);
});

function overview(scanRows = []) {
    return {
        protection: { Clouds: [{ NotProtectedItemCount: 13 }] },
        scan: { Records: scanRows },
        workload: { Records: [{ Name: "fake-secret", Count: 7 }] },
    };
}

function readOverviews(inputs) {
    return runHost(inputs.map((_, i) => request(i + 1, "get_data_security_overview", {})),
        { TEST_OVERVIEWS_JSON: JSON.stringify(inputs) });
}

test("real overview getter rejects malformed route objects and collection shapes independently", () => {
    const inputs = [];
    for (const route of ["protection", "scan", "workload"]) {
        const field = route === "protection" ? "Clouds" : "Records";
        for (const value of [[], 1, false, "text", null, {}, [overview()[route]],
            { [field]: null }, { [field]: {} }, { [field]: "text" }, { [field]: [false] }]) {
            inputs.push({ ...overview(), [route]: value });
        }
    }
    readOverviews(inputs).forEach((reply, i) => assert.equal(reply.error, "invalid_response", JSON.stringify(inputs[i])));
});

test("real overview getter sums explicit Fully counts and rejects malformed or unsafe totals", () => {
    const fully = Count => ({ Name: "Fully", Count });
    const examples = [
        [[], 0], [[fully(0)], 0], [[fully(4)], 4], [[fully(37)], 37],
        [[fully(4), { Name: "Partial", Count: 21 }, fully(37)], 41],
        [[fully(4), { Name: "Fully" }], null], [[fully(Number.MAX_SAFE_INTEGER), fully(1)], null],
        ...[null, -1, 1.2, true, [4], "invalid"].map(value => [[fully(4), fully(value)], null]),
    ];
    readOverviews(examples.map(([rows]) => overview(rows))).forEach((reply, i) => {
        assert.deepEqual(reply.data, {
            cloudCount: 1, totalNotProtectedItemCount: 13, fullyScannedWorkloadCount: examples[i][1],
            sensitiveInformationTypeWorkloadCount: 1,
        }, JSON.stringify(examples[i]));
    });
});

test("real scoring getter distinguishes absent, malformed, empty and populated categories", () => {
    const value = [{ scenario: "minimal" }, {
        scenario: "mixed", triggerGroupingCategories: [], indicatorGroupingCategories: [1, null, 2],
        extensibleIndicatorGroupingCategories: null, extensibleTriggerGroupingCategories: "invalid",
    }];
    const [reply] = runHost([request(1, "list_insider_risk_policy_scoring_defaults", { page: 1, pageSize: 2 })],
        { TEST_SCORING_JSON: JSON.stringify({ value }) });
    assert.deepEqual(reply.data, [{
        scenario: "minimal", triggerGroupingCategoryCount: null, indicatorGroupingCategoryCount: null,
        extensibleIndicatorGroupingCategoryCount: null, extensibleTriggerGroupingCategoryCount: null,
    }, {
        scenario: "mixed", triggerGroupingCategoryCount: 0, indicatorGroupingCategoryCount: 2,
        extensibleIndicatorGroupingCategoryCount: null, extensibleTriggerGroupingCategoryCount: null,
    }]);
});

test("device configuration policies filter before either form of pagination", async () => {
    const name = "purview_list_device_configuration_policies";
    await withStdio({}, async client => {
        const pilot = { id: "config-2", name: "Pilot", enabled: false, mode: "Enable" };
        for (const args of [{ limit: 1, offset: 1 }, { ...page, page: 2 }, { ...page, identity: pilot.id }, { limit: 1, name: "pilot" }]) {
            const result = await call(client, name, args);
            assert.deepEqual(result.structuredContent, { items: [pilot], limitReached: true });
        }
        for (const args of [{ limit: 1, offset: 499 }, { ...page, name: "Pil*" }, { ...page, name: "Pilot", identity: "config-1" }]) {
            const result = await call(client, name, args);
            assert.deepEqual(result.structuredContent, { items: [], limitReached: false });
        }
    });
});

test("device configuration policies reject malformed records and structured identities", () => {
    rejectWireResponses("list_device_configuration_policies", "Get-DeviceConfigurationPolicy",
        [...malformed, { PolicyId: "  " }, { PolicyId: null, PolicyGuid: null, Name: "  " },
            { Name: " ".repeat(500) + "truncated" }, { Identity: ["fake-secret"], Name: "Pilot" }, { Guid: {}, Name: "Pilot" },
            { Identity: "config", Name: ["fake-secret"] }, { Name: "Pilot", Mode: ["fake-secret"] },
            { Name: "Pilot", Enabled: [true] }, { Name: "Pilot", PolicyId: ["fake-secret"] }].map(row => ({ value: [row] })));
});

test("DLP settings reject malformed PolicyConfig records and array-valued endpoint scalars", () => {
    rejectWireResponses("get_dlp_settings", "GetDlpSetting", [
        ...malformed, { ResultData: [] }, { value: [false] }, { EndpointDlpGlobalSettingsPsws: 1 },
        ...["AdvancedClassificationEnabled", "AuditFileActivity", "BandwidthLimitEnabled", "DailyBandwidthLimitInMB"]
            .map(Setting => ({ EndpointDlpGlobalSettingsPsws: [{ Setting, Value: [true] }] })),
    ]);
});

test("records management checks each original value before interpreting disabled or blocking flags", () => {
    for (const suffix of ["AdvancedRecordVersioningDisabled", "AllowKeepLabelDeletionSharePoint",
        "AllowKeepLabelDeletionOneDrive", "MetadataEditBlockingEnabled"]) {
        rejectWireResponses("get_records_management_settings", "GetRecordsManagement" + suffix,
            [...malformed, ...[[], [false], [true], "no", "1", 0, 1, {}, null].map(value => ({ value }))]);
    }
});

test("DLP insights reject invalid reports, dates and per-policy alert counts before aggregation", () => {
    const report = fields => ({ ResultData: [{ Policies: [], ...fields }] });
    rejectWireResponses("get_dlp_alert_insights", "GetDlpAlertAgentPolicyInsight", [
        ...malformed, { ResultData: false }, { ResultData: [false] }, { ResultData: [null] }, { ResultData: [[{}]] },
        report({ Policies: {} }), report({ Policies: [false] }), report({ Policies: [null] }),
        ...["StartTime", "EndTime"].flatMap(key => [["2026-05-23T00:00:00Z"], 1, "tomorrow", "2026-02-30T00:00:00Z",
            "2026-01-01T00:00:00+01:70", "2026-01-01T00:00:00-00:60", "2026-01-01T00:00:00+14:01",
            "2026-01-01T24:00:00Z", "2026-01-01T00:60:00Z", "2026-01-01T00:00:60Z"]
            .map(value => report({ [key]: value }))),
        ...[[], [1], false, -1, 1.5, "2", "text", Number.MAX_SAFE_INTEGER + 1, null].map(AlertsGenerated =>
            report({ Policies: [{ AlertsGenerated }, { AlertsGenerated: 2 }] })),
        report({ Policies: [{ AlertsGenerated: Number.MAX_SAFE_INTEGER }, { AlertsGenerated: 1 }] }),
    ]);
});

test("data connector status validates all four raw routes and rejects boolean coercion", () => {
    for (const suffix of ["TenantLicense", "ProvisioningInfo", "LicenseStatus", "Job"]) {
        const bad = [[], [true], "false", "text", 1, null];
        const inputs = [[], 1, false, "text", null];
        if (suffix === "TenantLicense") inputs.push(...[[], false, {}, null].map(License => ({ License })));
        if (suffix === "Job") inputs.push(...[null, {}, false, "text", [null], [false]].map(Results => ({ Results })));
        if (suffix === "LicenseStatus") inputs.push(...bad.map(Results => ({ Results })));
        if (suffix === "ProvisioningInfo") {
            inputs.push(...bad.map(Results => ({ Results })));
            for (const key of ["CanUseConnectorService", "HasStorageAccount"]) {
                inputs.push(...bad.map(value => ({ Results: { CanUseConnectorService: true, HasStorageAccount: true, [key]: value } })));
            }
            inputs.push({ Results: { CanUseConnectorService: true, HasStorageAccount: true, AlreadyInUseJobNames: ["fake-secret"] } });
        }
        rejectWireResponses("get_data_connector_status", "GetPurviewDataConnector" + suffix, inputs);
    }
});

test("singleton output schemas reject malformed counts, flags, timestamps and extra fields", () => {
    const examples = {
        get_audit_overview: { auditEnabled: true, unifiedAuditLogEnabled: false, searchTotalCount: 0, searchHasMorePages: false },
        get_communication_compliance_overview: {
            isMaintenanceMode: false, shouldRedirectToCcs: true, policyCount: 0, systemPolicyCount: 0,
            customPolicyCount: 0, noticeTemplateCount: 0, settingCount: 0,
        },
        get_insider_risk_settings: {
            policyCount: 1, customIndicatorCount: 2, isComplianceOnboarded: true, isMdatpOnboarded: false,
            isMcasEnabled: false, isComplianceAlertsSharing: true, supportedMachineCount: 14,
        },
        get_dlp_settings: {
            applicationGroupCount: 1, printerGroupCount: 0, fileExtensionGroupCount: 3, removableMediaGroupCount: 4,
            advancedClassificationEnabled: false, auditFileActivityEnabled: true, bandwidthLimitEnabled: false, dailyBandwidthLimitInMb: 10,
        },
        get_records_management_settings: {
            enableRecordVersioning: false, allowDeletionOnSharePoint: true, allowDeletionOnOneDrive: false, allowEditingRecordProperties: true,
        },
        get_dlp_alert_insights: {
            startTime: "2026-05-23T00:00:00Z", endTime: "2026-05-30T00:00:00Z",
            policyCount: 0, ruleCount: 0, totalAlertsGenerated: Number.MAX_SAFE_INTEGER,
        },
        get_data_connector_status: {
            hasValidLicense: true, canUseConnectorService: true, hasStorageAccount: true, isReady: true, inUseJobCount: 0,
        },
    };
    for (const [op, items] of Object.entries(examples)) {
        const schema = outputs[op];
        assert.ok(schema.safeParse({ items }).success);
        assert.ok(!schema.safeParse({ items: { ...items, Raw: {} } }).success);
        for (const [key, value] of Object.entries(items)) {
            for (const invalid of [[value], {}, "invalid", -1, 0.5, Number.MAX_SAFE_INTEGER + 1]) {
                assert.ok(!schema.safeParse({ items: { ...items, [key]: invalid } }).success, key);
            }
        }
    }
});

test("bounded device configuration rows require a visible ID or name", () => {
    const valid = (id, name) => outputs.list_device_configuration_policies.safeParse({
        items: [{ id, name, mode: null, enabled: false }], limitReached: false,
    }).success;
    assert.equal(valid(null, null), false);
    assert.equal(valid("  ", null), false);
    assert.equal(valid(null, "Pilot"), true);
    assert.equal(valid("id", null), true);
});

test("DLP group counts reject primitive and nested rows in PSWS and fallback collections", () => {
    const inputs = [{ DlpAppGroupsPsws: ["{broken"] }, { DlpPrinterGroupsPsws: 1 }];
    for (const field of ["DlpAppGroups", "DlpPrinterGroups", "DlpExtensionGroups", "DlpRemovableMediaGroups"]) {
        for (const entry of [1, false, "text", null, [{}], [], "[{}]", "1"]) {
            inputs.push({ ResultData: [{ [field + "Psws"]: [entry] }] });
            const fallback = field === "DlpAppGroups" ? [entry] : { groups: [entry] };
            inputs.push({ ResultData: [{ [field]: JSON.stringify(fallback) }] });
        }
    }
    rejectWireResponses("get_dlp_settings", "GetDlpSetting", inputs);
});

test("DLP group counts accept native objects, PSWS JSON objects and grouped fallback JSON", () => {
    const groups = {
        DlpAppGroupsPsws: ['{"Name":"fake-secret","Apps":[]}'],
        DlpPrinterGroupsPsws: [{ groupName: "fake-secret", printers: [] }],
        DlpExtensionGroups: '{"groups":[{"groupName":"fake-secret","extensions":[]}]}',
        DlpRemovableMediaGroups: '{"groups":[{"groupName":"fake-secret","removableMedia":[]}]}',
    };
    const [reply] = wireResponses("get_dlp_settings", "GetDlpSetting", [{ ResultData: [groups] }]);
    assert.deepEqual(reply.data, {
        applicationGroupCount: 1, printerGroupCount: 1, fileExtensionGroupCount: 1, removableMediaGroupCount: 1,
        advancedClassificationEnabled: null, auditFileActivityEnabled: null, bandwidthLimitEnabled: null, dailyBandwidthLimitInMb: null,
    });
});

test("DLP projected settings validate original values before JSON decoding and scalar conversion", () => {
    const inputs = [];
    for (const Setting of ["AdvancedClassificationEnabled", "AuditFileActivity", "BandwidthLimitEnabled", "DailyBandwidthLimitInMB"]) {
        const invalid = [null, [true], [1], "[true]", "[1]", {}, "{}", "yes", ""];
        invalid.push(...(Setting === "DailyBandwidthLimitInMB" ? [true, -1, 1.5, "1.5", 2147483648, "2147483648", "9007199254740992", Number.MAX_SAFE_INTEGER + 1] : [1, "1"]));
        for (const Value of invalid) inputs.push({ EndpointDlpGlobalSettingsPsws: [{ Setting, Value }] });
    }
    inputs.push({ EndpointDlpGlobalSettingsPsws: ['{"Setting":"DailyBandwidthLimitInMB","Value":1.0}'] });
    rejectWireResponses("get_dlp_settings", "GetDlpSetting", inputs);
    const [max] = wireResponses("get_dlp_settings", "GetDlpSetting", [
        { EndpointDlpGlobalSettingsPsws: [{ Setting: "DailyBandwidthLimitInMB", Value: 2147483647 }] },
    ]);
    assert.equal(max.data.dailyBandwidthLimitInMb, 2147483647);
});

test("DLP insights distinguish valid empty reports from malformed upstream responses", () => {
    const replies = wireResponses("get_dlp_alert_insights", "GetDlpAlertAgentPolicyInsight", [
        { ResultData: [] }, { ResultData: [{}] }, { ResultData: [{ Policies: null }] }, { ResultData: { Policies: [] } },
        { ResultData: [{ StartTime: "2026-01-01T01:30:00+01:30", EndTime: "2026-01-01T02:00:00Z" }] },
    ]);
    const empty = { startTime: null, endTime: null, policyCount: 0, ruleCount: 0, totalAlertsGenerated: 0 };
    for (const reply of replies.slice(0, 4)) assert.deepEqual(reply.data, empty);
    assert.deepEqual(replies[4].data, {
        ...empty, startTime: "2026-01-01T00:00:00.0000000+00:00", endTime: "2026-01-01T02:00:00.0000000+00:00",
    });
});

test("connector status defaults omitted fields to false and zero", () => {
    const op = "get_data_connector_status";
    const [empty] = runHost([request(1, op, {})], { TEST_EMPTY_CONNECTORS: "1" });
    assert.deepEqual(empty.data, {
        hasValidLicense: false, canUseConnectorService: false, hasStorageAccount: false, isReady: false, inUseJobCount: 0,
    });
    const [partial] = wireResponses(op, "GetPurviewDataConnectorProvisioningInfo", [{ Results: { HasStorageAccount: true } }]);
    assert.deepEqual(partial.data, {
        hasValidLicense: true, canUseConnectorService: false, hasStorageAccount: true, isReady: false, inUseJobCount: 0,
    });
});

test("an explicit invalid response takes precedence over an earlier captured 404", () => {
    for (const operation of [...metadataLists, ...postureSummaries, "get_device_health", ...wave21Lists, ...wave21Summaries, "get_data_connector_status", "get_information_barrier_analytics_settings",
        "get_compliance_manager_tenant_filters", "get_insider_risk_settings", "list_communication_compliance_settings",
        "list_dlp_sit_rule_packages"]) {
        const args = operation.startsWith("list_") ? page : {};
        const [first, next] = runHost([request(1, operation, args), request(2, operation, args)],
            { TEST_STATUS: "404-then-invalid", TEST_STATUS_ONCE: "1" });
        assert.equal(first.error, "invalid_response", operation);
        assert.equal(next.ok, true, operation);
    }
});

test("metadata pages omit private data and XML in both pagination modes", async () => {
    await withStdio({}, async client => {
        for (const [operation, second] of [
            [caseAdmins[0], { id: null, roleName: null, type: null }],
            ["list_communication_compliance_notice_templates", { id: null, name: "Pilot",
                createdDateTime: null, lastModifiedDateTime: null }],
            ["list_protection_compliance_policies", { id: null, name: "Pilot", mode: null, enabled: null }],
            ["list_insider_risk_tags", { id: null, name: "Pilot", tagType: null, category: null }],
            ["list_role_definitions", { id: null, name: "Pilot", roleType: null, isEnabled: false, isBuiltIn: false, isCustom: true }],
            ...filePlanRoutes.map(([op]) => [op, { id: null, name: "Pilot", readOnly: null, propertyType: null,
                ...(op === "list_file_plan_citations" ? { jurisdiction: null } : {}) }]),
            ["list_data_connectors", { id: "partner", name: null, category: null, publisher: null, isBuiltIn: false, isInPreview: true }],
            ["list_subscribed_skus", { id: null, skuId: null, skuPartNumber: "P2", capabilityStatus: null,
                consumedUnits: null, prepaidEnabledUnits: null, appliesTo: null }],
            ["list_directory_roles", { id: null, name: "Writer", roleTemplateId: null }],
            ["list_service_announcement_messages", { id: null, title: "News", category: null, severity: null,
                isMajorChange: null, startDateTime: null, lastModifiedDateTime: null }],
            ["list_conditional_access_policies", { id: null, name: "Pilot", state: null, createdDateTime: null, modifiedDateTime: null }],
            ["list_mcas_app_connectors", { id: null, name: "Other", status: null, appId: null }],
            ["list_administrative_units", { id: null, name: "West", membershipType: null, visibility: null, isMemberManagementRestricted: true }],
            ["list_communication_compliance_settings", { settingType: "CrossPolicyRemediation", id: "remediation",
                createdDateTime: null, lastModifiedDateTime: null }],
            ["list_dlp_sit_rule_packages", { id: "custom", name: "Custom", isDefault: false, version: "1.2",
                publisher: null, rulePackId: "pack-2" }],
        ]) {
            const name = "purview_" + operation;
            const first = await call(client, name, { limit: 1 });
            assert.deepEqual(first, await call(client, name, page));
            assert.ok(Buffer.byteLength(JSON.stringify(first)) < 1024);
            for (const input of [{ limit: 1, offset: 1 }, { page: 2, pageSize: 1 }]) {
                const reply = await call(client, name, input);
                assert.deepEqual(reply.structuredContent, { items: [second], limitReached: true });
            }
            assert.deepEqual((await call(client, name, { limit: 1, offset: 499 })).structuredContent,
                { items: [], limitReached: false });
        }
    });
});

test("Communication Compliance validates raw setting types and ISO timestamps before getter coercions", () => {
    const inputs = [...malformed, ...[null, " ", ["Privacy"], "[1]", {}, 1, false, " ".repeat(500) + "x"].map(SettingType => ({ SettingType }))];
    for (const field of ["CreatedDateTime", "LastModifiedDateTime", "Id"]) {
        for (const value of [[], {}, false, 1, ...(field === "Id" ? [] : ["13:37", "12.5", "2026-02-29T00:00:00Z",
            "2026-01-01T00:00:00+01:70", "2026-01-01T00:00:00-14:01"])]) {
            inputs.push({ SettingType: "Privacy", [field]: value });
        }
    }
    rejectWireResponses("list_communication_compliance_settings", "GetCommunicationCompliancePrivacySetting", inputs);
});

test("Information Barriers distinguishes an empty result from invalid envelopes, settings and flags", () => {
    const op = "get_information_barrier_analytics_settings";
    const route = "GetPurviewInformationBarrierAnalyticsSetting";
    const settings = TenantSettings => ({ ResultData: [{ TenantSettings }] });
    const flags = IsRiskSpotlightingAnalyticsEnabled => settings({ IsRiskSpotlightingAnalyticsEnabled });
    rejectWireResponses(op, route, [...malformed, [flags(true)], ...malformed.slice(1).map(ResultData => ({ ResultData })),
        ...malformed.map(row => ({ ResultData: [row] })), ...[[], null, 1, false, "[]", "[{}]", "{bad"].map(settings),
        ...[1, "yes", "[true]", [true], [], {}].map(flags), settings('{"IsRiskSpotlightingAnalyticsEnabled":[false]}')]);
    const [empty, enabled] = wireResponses(op, route, [{ ResultData: [] }, flags(true)]);
    assert.deepEqual(empty.data, { riskSpotlightingAnalyticsEnabled: null,
        description: "Information Barriers analytics settings are not available." });
    assert.equal(enabled.data.riskSpotlightingAnalyticsEnabled, true);
});

test("Information Barriers parses strict boolean strings from tenant settings", () => {
    const op = "get_information_barrier_analytics_settings";
    const route = "GetPurviewInformationBarrierAnalyticsSetting";
    const response = IsRiskSpotlightingAnalyticsEnabled => ({
        ResultData: [{ TenantSettings: { IsRiskSpotlightingAnalyticsEnabled } }],
    });
    const replies = wireResponses(op, route, ["true", "false", "TRUE", "FaLsE", true, false].map(response));
    assert.deepEqual(replies.map(reply => reply.data?.riskSpotlightingAnalyticsEnabled), [true, false, true, false, true, false]);
    rejectWireResponses(op, route, [" true", "false ", "true\n", "", "1", "yes", "[true]", 1, ["true"], null].map(response));
});

test("tenant filters reject malformed groups and bound the category list without exposing values", () => {
    const op = "get_compliance_manager_tenant_filters";
    const route = "GetComplianceManagerTenantFilters";
    const wrap = allEligibleFilters => ({ allEligibleFilters });
    rejectWireResponses(op, route, [...malformed, [wrap([])], ...[1, false, "text", null, "[{}]", [1], [null], [[]],
        ["text"], [{}], [{ values: null }], { service: ["[1]"] }, { service: { values: null } }, { service: false }, { service: [null] }, { service: [[]] }, { service: [1] },
        [{ name: ["service"] }], [{ values: "[1]" }]].map(wrap)]);
    const groups = Array.from({ length: 51 }, () => ({ name: "fake-secret", values: ["fake-secret"] }));
    const [empty, list, many] = wireResponses(op, route, [wrap({}), wrap([]), wrap(groups)]);
    assert.deepEqual(empty.data, { filterCategoryCount: 0, categories: [] });
    assert.deepEqual(list.data, empty.data);
    assert.equal(many.data.filterCategoryCount, 51);
    assert.deepEqual(many.data.categories, Array(50).fill({ name: null, valueCount: 1 }));
});

test("timestamp-shaped tenant filter strings count without exposing the values", () => {
    const [reply] = wireResponses("get_compliance_manager_tenant_filters", "GetComplianceManagerTenantFilters",
        [{ allEligibleFilters: { service: ["2026-01-01T12:00:00Z"] } }]);
    assert.deepEqual(reply.data, { filterCategoryCount: 1, categories: [{ name: "service", valueCount: 1 }] });
});

test("Insider Risk counts only validated policy collections and consistent page totals", () => {
    const op = "get_insider_risk_settings";
    const route = "GetInsiderRiskPolicy";
    const row = { Name: "fake-secret" };
    const page = Array(200).fill(row);
    const replies = wireResponses(op, route, [
        [], [row], { value: [row, row] }, { value: row }, { ResultData: [], LastPage: true, TotalResultCount: 0 },
        { ResultData: page, LastPage: false, TotalResultCount: 213 },
        { ResultData: page, LastPage: true, TotalResultCount: 200 },
    ]);
    assert.deepEqual(replies.map(reply => reply.data?.policyCount), [0, 1, 2, 1, 0, 213, 200]);
    const [failure] = wireResponses(op, route, [{ ResultData: [], ErrorData: { ErrorMessage: "fake-secret" } }]);
    assert.equal(failure.error, "upstream_failed");
});

test("Insider Risk accepts the DataInsights integer -1 sentinel only on the last page", () => {
    const op = "get_insider_risk_settings";
    const route = "GetInsiderRiskPolicy";
    const page = { LastPage: true, TotalResultCount: -1, RecordCount: 1, ResultData: [{ Name: "fake-secret" }] };
    const [single, empty] = wireResponses(op, route, [page, { ...page, RecordCount: 0, ResultData: [] }]);
    assert.equal(single.data?.policyCount, 1);
    assert.equal(empty.data?.policyCount, 0);
    rejectWireResponses(op, route, [
        { ...page, LastPage: false }, { ...page, LastPage: undefined }, { ...page, LastPage: "true" },
        ...[-2, "-1", [-1], JSON.rawJSON("-1.0")].map(TotalResultCount => ({ ...page, TotalResultCount })),
    ]);
});

test("Insider Risk rejects malformed policy envelopes and ambiguous totals before normalization", () => {
    const row = { Name: "fake-secret" };
    rejectWireResponses("get_insider_risk_settings", "GetInsiderRiskPolicy", [
        null, {}, 1, false, "x", [null], { value: false }, { value: null }, { value: [null] },
        { ResultData: [null] }, { ResultData: [[{}]] }, { ResultData: null }, { ResultData: [row], value: [] },
        { ResultData: [row], LastPage: false }, { ResultData: [row], LastPage: "true" },
        { ResultData: [row], LastPage: true, TotalResultCount: 2 }, { value: [row], TotalResultCount: 0 },
        { ResultData: Array(200).fill(row) },
        ...[1, 0, -1, 2.5, [2], "2", null, Number.MAX_SAFE_INTEGER + 1]
            .map(TotalResultCount => ({ ResultData: [row], LastPage: false, TotalResultCount })),
    ]);
});

test("Insider Risk maps indicator limit integer cast failures to invalid_response", () => {
    rejectWireResponses("get_insider_risk_settings", "GetPurviewInsiderRiskIndicatorLimit",
        ["overallDefLimit", "maxDefLimitPerIndicator"].flatMap(field =>
            [[1, 2], 1e300].map(value => ({ variantLimits: { [field]: value } }))));
});

test("Insider Risk validates raw status, flags and counts before casts", () => {
    const op = "get_insider_risk_settings";
    const status = { isComplianceOnboarded: true, isMdatpOnboarded: false, complianceAlertsSharing: false, supportedMachinesCount: 0 };
    const inputs = [...malformed, [status]];
    const badFlags = [[], [true], "[true]", 1, "yes", "false", {}, null];
    for (const key of ["isComplianceOnboarded", "isMdatpOnboarded", "complianceAlertsSharing"]) {
        inputs.push(...badFlags.map(value => ({ ...status, [key]: value })));
    }
    inputs.push(...[-1, 1.5, [], [1], "[1]", true, null, {}, Number.MAX_SAFE_INTEGER + 1]
        .map(supportedMachinesCount => ({ ...status, supportedMachinesCount })));
    rejectWireResponses(op, "GetPurviewInsiderRiskTenantStatus", inputs);
    rejectWireResponses(op, "GetPurviewInsiderRiskMcasEnabled", [...malformed, ...badFlags.map(value => ({ value }))]);
    rejectWireResponses(op, "GetPurviewInsiderRiskIndicatorLimit", [[], null, false, 1]);
    rejectWireResponses(op, "GetPurviewInsiderRiskCustomIndicator", [[], null, 1, ...[1, null, "x", [1]].map(row => ({ value: [row] }))]);
});

test("SIT packages reject malformed identities and structured metadata, even with valid fallbacks", () => {
    const rows = [...malformed, { Name: " ", RuleCollectionName: "" }, { Name: " ".repeat(500) + "x" },
        { Name: "Pilot", IsDefault: "yes" }, { Name: "Pilot", IsDefault: "[true]" }];
    for (const field of ["Id", "RulePackageId", "Identity", "Name", "RuleCollectionName", "IsDefault", "Version", "Publisher", "RulePackId"]) {
        for (const bad of [["x"], "[1]", {}, 1]) rows.push({ Name: "Pilot", Id: "id", RuleCollectionName: "Fallback", [field]: bad });
    }
    rejectWireResponses("list_dlp_sit_rule_packages", "Get-DlpSensitiveInformationTypeRulePackage", rows.map(row => ({ value: [row] })));
});

test("invalid settings and package metadata cannot hide outside the requested page", () => {
    rejectWireResponses("list_communication_compliance_settings", "GetCommunicationCompliancePolicyMatchPreservationSetting",
        [{ SettingType: " " }]);
    rejectWireResponses("list_dlp_sit_rule_packages", "Get-DlpSensitiveInformationTypeRulePackage",
        [{ value: [{ Name: "First" }, { Name: "Second", Publisher: ["hidden"] }] }]);
});

test("Wave 20B output schemas enforce identities, offset bounds and private field exclusions", () => {
    const validRow = (op, row) => outputs[op].safeParse({ items: [row], limitReached: true }).success;
    const setting = { settingType: "Privacy", id: null, createdDateTime: null, lastModifiedDateTime: null };
    const pkg = { id: null, name: "Built-in", isDefault: true, version: null, publisher: null, rulePackId: null };
    assert.ok(validRow("list_communication_compliance_settings", setting));
    assert.ok(validRow("list_dlp_sit_rule_packages", pkg));
    for (const change of [{ settingType: " " }, { createdDateTime: "2026-01-01T00:00:00+14:01" }, { value: "private" }]) {
        assert.ok(!validRow("list_communication_compliance_settings", { ...setting, ...change }));
    }
    for (const change of [{ name: null }, { id: [], name: "ok" }, { name: " " }, { ruleCollection: "xml" }]) {
        assert.ok(!validRow("list_dlp_sit_rule_packages", { ...pkg, ...change }));
    }
    for (const change of [{ riskSpotlightingAnalyticsEnabled: "[true]" }, { description: "x".repeat(501) }, { tenantId: "private" }]) {
        assert.ok(!outputs.get_information_barrier_analytics_settings.safeParse({
            items: { riskSpotlightingAnalyticsEnabled: null, description: "Unavailable", ...change },
        }).success);
    }
    for (const categories of [[{ name: "private", valueCount: 1 }], Array(51).fill({ name: null, valueCount: 0 })]) {
        assert.ok(!outputs.get_compliance_manager_tenant_filters.safeParse({
            items: { filterCategoryCount: categories.length, categories },
        }).success);
    }
});

test("audit overview validates the portal config, boolean endpoint and raw search page before coercion", () => {
    const op = "get_audit_overview";
    const config = { UnifiedAuditLogIngestionEnabled: true, UnifiedAuditLogFirstOptInDate: null };
    rejectWireResponses(op, "GetAdminAuditLogConfig", [...malformed, [config],
        ...invalidFlags.map(UnifiedAuditLogIngestionEnabled => ({ UnifiedAuditLogIngestionEnabled })),
        ...[[], 1, "yesterday", "2026-01-01T00:00:00+01:70"].map(UnifiedAuditLogFirstOptInDate => ({ ...config, UnifiedAuditLogFirstOptInDate }))]);
    rejectWireResponses(op, "GetAuditEnabled", invalidFlags);
    const empty = { pageResult: [], totalCount: 0, continuationToken: null };
    rejectWireResponses(op, "GetAuditLogSearch", [...malformed, [empty], { pageResult: [] }, { totalCount: 1 },
        { ...empty, pageResult: [null] }, { ...empty, continuationToken: [true] }, { ...empty, hasMorePages: "false" },
        ...invalidCounts.map(totalCount => ({ ...empty, totalCount })),
        ...["pageNumber", "pageSize", "totalPages", "currentPageResultCount", "resultIndexOffset"].map(key => ({ ...empty, [key]: [1] }))]);
    for (const reply of wireResponses(op, "GetAuditLogSearch", [empty, { ...empty, pageResult: null }])) {
        assert.deepEqual(reply.data, { auditEnabled: false, unifiedAuditLogEnabled: true, searchTotalCount: 0, searchHasMorePages: false });
    }
    const [dated] = wireResponses(op, "GetAdminAuditLogConfig", [{ ...config, UnifiedAuditLogFirstOptInDate: "2023-02-08T05:41:03.181563Z" }]);
    assert.equal(dated.data.searchTotalCount, 2);
});

test("communication overview checks service, capability and setting responses before counting", () => {
    const op = "get_communication_compliance_overview";
    const service = { IsMaintenanceMode: false, ShouldRedirectToCcs: true };
    rejectWireResponses(op, "GetCommunicationComplianceServiceSetting", [...malformed, [service],
        ...Object.keys(service).flatMap(key => invalidFlags.map(value => ({ ...service, [key]: value })))]);
    rejectWireResponses(op, "TestCommunicationComplianceCapability", [...malformed, [{ CBACCheckResult: true }],
        ...invalidFlags.map(CBACCheckResult => ({ CBACCheckResult }))]);
    for (const type of ["Privacy", "CrossPolicyRemediation", "PolicyMatchPreservation"]) {
        rejectWireResponses(op, "GetCommunicationCompliance" + type + "Setting", [...malformed, [{ SettingType: type }],
            { SettingType: [type] }, { SettingType: type, CreatedDateTime: "2026-01-01T00:00:00+01:70" }]);
    }
});

test("communication overview distinguishes empty collections from malformed policy and template envelopes", () => {
    const op = "get_communication_compliance_overview";
    for (const [route, field] of [["GetCommunicationCompliancePolicy", "policyCount"], ["GetCommunicationComplianceNoticeTemplate", "noticeTemplateCount"]]) {
        const inputs = [...malformed, [{ value: [] }], ...[null, 1, {}, "[]", [null], [1], [{}], [[{}]]].map(value => ({ value }))];
        inputs.push({ value: [], error: { code: "InternalError", message: "fake-secret" } }, { value: [], error: null });
        if (field === "policyCount") inputs.push(...invalidFlags.map(IsSystemPolicy => ({ value: [{ IsSystemPolicy }] })));
        rejectWireResponses(op, route, inputs);
        const [failed, empty] = wireResponses(op, route, [
            { value: [], ErrorData: { ErrorMessage: "fake-secret" } }, { value: [] },
        ]);
        assert.equal(failed.error, "upstream_failed");
        assert.equal(empty.data[field], 0);
        if (field === "policyCount") {
            assert.equal(empty.data.systemPolicyCount, 0);
            assert.equal(empty.data.customPolicyCount, 0);
        }
    }
});

test("all five Wave 21B reads reject duplicate JSON members before the sibling transports normalize them", () => {
    const graphPage = JSON.stringify({
        value: [], "@odata.nextLink": "https://graph.microsoft.com/v1.0/directory/administrativeUnits?$skiptoken=fake-secret",
    });
    for (const [op, raw] of [
        ["get_audit_overview", { GetAuditLogSearch: '{"pageResult":[],"totalCount":-1,"totalCount":0}' }],
        ["get_audit_overview", { GetAdminAuditLogConfig: '{"UnifiedAuditLogIngestionEnabled":1,"UnifiedAuditLogIngestionEnabled":true}' }],
        ["get_communication_compliance_overview", { GetCommunicationCompliancePolicy: '{"value":null,"value":[]}' }],
        ["get_communication_compliance_overview", { GetCommunicationComplianceNoticeTemplate: '{"value":[{"Id":"fake-secret","id":"notice"}]}' }],
        ["list_data_connectors", { GetPurviewDataConnectorCatalog: '{"Results":[{"Name":"fake-secret","Name":"chat","IsBuiltIn":true,"IsInPreview":false}]}' }],
        ["list_administrative_units", { GetPurviewAdministrativeUnit: '{"value":[{"id":"unit","isMemberManagementRestricted":0,"isMemberManagementRestricted":false}]}' }],
        ["list_administrative_units", { GetPurviewAdministrativeUnit: graphPage, administrativeUnits: '{"value":null,"value":[]}' }],
        ["get_ocr_settings", { GetPurviewOcrConfiguration: '{"ResultData":[{"Mode":"Enable","Enabled":1,"Enabled":true,"IsOcrUsageBlocked":false}]}' }],
    ]) {
        const args = op.startsWith("get_") ? {} : page;
        const [rejected, next] = runHost([request(1, op, args), request(2, op, args)], { TEST_RAW_HTTP_JSON: JSON.stringify(raw) });
        assert.deepEqual(rejected, { id: "1", ok: false, error: "invalid_response" }, Object.keys(raw).join(", "));
        assert.equal(next.ok, true, op);
    }
});

for (const [op, route, field, row, strings, flags] of [
    ["list_data_connectors", "GetPurviewDataConnectorCatalog", "Results",
        { Name: "connector", IsBuiltIn: true, IsInPreview: false }, ["Name", "DisplayName", "Category", "Publisher"], ["IsBuiltIn", "IsInPreview"]],
    ["list_administrative_units", "GetPurviewAdministrativeUnit", "value",
        { id: "unit", isMemberManagementRestricted: true }, ["id", "displayName", "membershipType", "visibility"], ["isMemberManagementRestricted"]],
]) {
    test(op + " validates the collection and every raw row, including after the requested page", () => {
        const collection = value => ({ [field]: value });
        const badRows = [...malformed, ...[" ", null, " ".repeat(500) + "x"].map(value => ({ ...row, [strings[0]]: value })),
            ...strings.flatMap(key => [["fake-secret"], "[1]", 1, {}].map(value => ({ ...row, [key]: value }))),
            ...flags.flatMap(key => invalidFlags.map(value => ({ ...row, [key]: value })))];
        rejectWireResponses(op, route, [...malformed, [collection([row])], ...[null, false, row, "[]"].map(collection),
            ...badRows.map(bad => collection([row, bad]))]);
        const [empty, bounded] = wireResponses(op, route, [collection([]), collection([{ ...row, [strings[1]]: "x".repeat(501) }])]);
        assert.deepEqual(empty.data, []);
        assert.equal(bounded.data[0].name, "x".repeat(500));
        for (const change of [{ id: null, name: null }, { id: " ", name: null }, { name: ["x"] }, { Raw: row }]) {
            assert.ok(!outputs[op].safeParse({ items: [{ ...bounded.data[0], ...change }], limitReached: true }).success);
        }
    });
}

test("OCR validates the entire singleton envelope and original values, with nullable status strings", () => {
    const op = "get_ocr_settings";
    const route = "GetPurviewOcrConfiguration";
    const setting = { Mode: "Enable", Enabled: false, IsOcrUsageBlocked: true };
    const wrap = row => ({ ResultData: [row] });
    rejectWireResponses(op, route, [...malformed, [wrap(setting)], ...[[], null, 1, setting, [setting, setting]].map(ResultData => ({ ResultData })),
        ...malformed.map(wrap), wrap({ ...setting, Mode: " " }),
        ...["Mode", "OcrEstimationState", "DistributionStatus", "DistributionSyncStatus"].flatMap(key =>
            [["secret"], "[true]", "[1]", {}, 1, false].map(value => wrap({ ...setting, [key]: value }))),
        ...["Enabled", "IsOcrUsageBlocked"].flatMap(key => invalidFlags.map(value => wrap({ ...setting, [key]: value })))]);
    const [valid] = wireResponses(op, route, [wrap({ ...setting, DistributionStatus: null, DistributionSyncStatus: "Unknown" })]);
    assert.deepEqual(valid.data, { mode: "Enable", isEnabled: false, isUsageBlocked: true,
        estimationState: null, distributionStatus: null, distributionSyncStatus: "Unknown" });
    for (const change of [{ mode: "" }, { isEnabled: 1 }, { estimationState: [] }, { Scope: "secret" }]) {
        assert.ok(!outputs[op].safeParse({ items: { ...valid.data, ...change } }).success);
    }
});

test("administrative unit continuations validate the destination and preserve HTTP status without disclosing links", () => {
    const op = "list_administrative_units";
    const route = "GetPurviewAdministrativeUnit";
    const first = { value: [], "@odata.nextLink": "https://graph.microsoft.com/v1.0/directory/administrativeUnits?$skiptoken=fake-secret" };
    rejectWireResponses(op, route, [{ ...first, "@odata.nextLink": ["fake-secret"] }]);
    for (const [status, code] of [[200, null], [401, "not_connected"], [403, "access_denied"], [404, "not_found"]]) {
        const [reply, next] = runHost([request(1, op), request(2, op)], {
            TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([first, { value: [] }]), TEST_GRAPH_STATUS: String(status),
        });
        if (code) assert.equal(reply.error, code);
        else assert.equal(reply.data[0].id, "next");
        if (status === 401 || status === 403) assert.equal(next.error, "not_connected");
        else assert.deepEqual(next.data, []);
    }
    // A later Resolve-PurviewGraphNextLink failure takes precedence over 404 only.
    for (const [status, code] of [[401, "not_connected"], [403, "access_denied"], [404, "invalid_response"]]) {
        const log = marker(`graph-invalid-link-${status}`);
        const [reply, next] = runHost([request(1, op), request(2, op)], {
            TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([first, { value: [] }]), TEST_GRAPH_STATUS: String(status),
            TEST_GRAPH_INVALID_NEXT_LINK: "1", TEST_MARKER: log,
        });
        assert.equal(reply.error, code);
        if (status === 404) assert.deepEqual(next.data, []);
        else assert.equal(next.error, "not_connected");
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
            ["connect", "verify", "read", status === 404 ? "read" : "disconnect"]);
    }
});

test("role definitions validate raw flags and identities before coercion, including off-page rows", () => {
    const op = "list_role_definitions";
    const route = "GetPurviewRoleDefinition";
    const rows = [
        ...malformed, [roleRow], { ...roleRow, error: {} }, { ...roleRow, RoleIdentifier: [roleRow.RoleIdentifier] },
        { ...roleRow, DisplayName: " ", RoleIdentifier: {} }, { ...roleRow, DisplayName: " ".repeat(500) + "x", RoleIdentifier: null },
        ...["IsEnabled", "IsBuiltIn", "IsCustom"].flatMap(key => invalidFlags.map(value => ({ ...roleRow, [key]: value }))),
        ...[["x"], "[1]", {}, 1].flatMap(value => [
            { ...roleRow, DisplayName: value },
            ...["Name", "RoleId", "RoleType"].map(field => ({ ...roleRow, RoleIdentifier: { [field]: value } })),
        ]),
    ];
    rejectWireResponses(op, route, [...malformed.slice(1), roleRow, { value: [], error: {} }, ...rows.map(row => [roleRow, row])]);
    const [empty, single] = wireResponses(op, route, [[], [{ ...roleRow, DisplayName: "x".repeat(501) }]]);
    assert.deepEqual(empty.data, []);
    assert.equal(single.data[0].name.length, 500);
});

for (const [op, route] of filePlanRoutes) {
    test(`${op} validates envelopes, identities, flags and bounded text across all pages`, () => {
        const row = { Name: "File plan" };
        const fields = ["Id", "Guid", "Identity", "Name", "DisplayName", "UnrestrictedName", "PropertyType"];
        if (op === "list_file_plan_citations") fields.push("CitationJurisdiction");
        const rows = [...malformed, { UnrestrictedName: " " }, { Name: " ".repeat(500) + "x" },
            ...invalidFlags.map(ReadOnly => ({ ...row, ReadOnly })),
            ...fields.flatMap(field => [["x"], "[1]", {}, 1].map(value => ({ ...row, [field]: value })))];
        rejectWireResponses(op, route, [...malformed.slice(1), { value: [], ResultData: [] },
            { value: [], error: null }, { value: [], error: { message: "fake-secret" } },
            ...[null, false, "[]", row, [null], [[row]]].map(value => ({ value })),
            ...rows.map(bad => ({ value: [row, bad] }))]);
        const [empty, bare, single] = wireResponses(op, route, [[], [row], { value: [{ Id: "id", CitationJurisdiction: "x".repeat(501) }] }]);
        assert.deepEqual(empty.data, []);
        assert.equal(bare.data[0].name, row.Name);
        assert.equal(single.data[0].id, "id");
        if (op === "list_file_plan_citations") assert.equal(single.data[0].jurisdiction.length, 500);
    });
}

test("device health checks all five raw count envelopes without accepting strings or arrays", () => {
    for (const suffix of ["UpdatedCountLast1Day", "CountLast1Day", "CountLast3Day", "CountLast7Day", "CountLast30Day"]) {
        rejectWireResponses("get_device_health", "GetPurviewDevice" + suffix, [
            ...malformed, [{ Count: 1 }], { Count: 0, error: { code: "fake-secret" } }, { value: [], error: {} },
            ...invalidCounts.map(Count => ({ Count })),
        ]);
    }
});
