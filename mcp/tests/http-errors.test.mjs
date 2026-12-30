import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { cases } from "./fixture.mjs";
import {
    page, filePlanRoutes, proxyMetadataRoutes, graphRoutes, connectorRoute, connectorPage,
    journaling, caseAdmins, aggregateRoutes, indicatorLimits, wave21Lists, wave21Summaries,
    wave16Lists, wave16Status, request, marker, runHost, rejectWireResponses, metadataLists, postureSummaries,
} from "./host-fixture.mjs";

const proxy = [...wave21Lists, ...wave21Summaries, ...wave16Lists, ...wave16Status, "list_communication_compliance_settings",
    "get_information_barrier_analytics_settings", "get_compliance_manager_tenant_filters", "get_insider_risk_settings", "list_insider_risk_policy_scoring_defaults",
    "get_insider_risk_onboarding_checklist", "get_data_security_overview", "get_dlp_settings",
    "get_records_management_settings", "get_dlp_alert_insights", "get_data_connector_status"];
const admin = [
    "list_audit_log_retention_policies", "list_compliance_searches", "list_compliance_search_actions",
    "list_compliance_cases", "list_auto_sensitivity_label_rules", "list_dlp_keyword_dictionaries",
    "list_app_retention_rules", "list_hold_compliance_policies", "list_supervisory_review_policies",
    "list_supervisory_review_rules", "list_file_plan_departments", "list_transport_rules",
    "get_organization_config", "list_accepted_domains", "list_remote_domains", "list_inbound_connectors",
    "list_outbound_connectors", "list_device_tenant_policies", "list_device_configuration_policies",
    "list_dlp_sit_rule_packages", "list_management_role_assignments", "list_role_assignment_policies",
    "list_case_hold_rules",
];
const exchange = ["list_exchange_retention_policies", "list_exchange_retention_tags", "list_journal_rules", "list_management_roles"];
const inputs = new Map(cases.map(([, op, args]) => [op, args]));

function read(id, op) {
    assert.ok(inputs.has(op), op);
    return request(id, op, inputs.get(op));
}

// A recoverable error and a successful retry must occur on the same
// connection. Check the IDs too, so a missing response cannot shift the batch.
function checkRecovery(operations, error, fixture) {
    const requests = operations.flatMap((op, i) => [read(i * 2 + 1, op), read(i * 2 + 2, op)]);
    const replies = runHost(requests, fixture);
    operations.forEach((op, i) => {
        assert.deepEqual(replies[i * 2], { id: requests[i * 2].id, ok: false, error }, op);
        assert.equal(replies[i * 2 + 1].ok, true, op);
        assert.equal(replies[i * 2 + 1].id, requests[i * 2 + 1].id, op);
    });
}

for (const [label, surface, operations, data] of [
    ["proxy", "proxy", proxy], ["portal", "portal", ["get_audit_overview"]],
    ["Admin", "admin", admin], ["Exchange", "admin", exchange],
    ["journal transport", "admin", ["list_journal_rules"], "transport-config"],
]) {
    test(`${label} getters propagate 404 and permit a successful retry`, () => {
        const log = marker(label + "-404");
        checkRecovery(operations, "not_found", {
            TEST_STATUS: surface + "404", TEST_STATUS_ALTERNATE: "1", TEST_MARKER: log, TEST_DATA: data,
        });
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
            ["connect", "verify", ...operations.flatMap(() => ["read", "read"])]);
    });
}

test("an explicit invalid response takes precedence over an earlier captured 404", () => {
    const operations = [...metadataLists, ...postureSummaries, "get_device_health", ...wave21Lists, ...wave21Summaries, "get_data_connector_status", "get_information_barrier_analytics_settings",
        "get_compliance_manager_tenant_filters", "get_insider_risk_settings", "list_communication_compliance_settings",
        "list_dlp_sit_rule_packages"];
    checkRecovery(operations, "invalid_response", { TEST_STATUS: "404-then-invalid", TEST_STATUS_ALTERNATE: "1" });
});

// Connection.ps1 maps the exception and ReadOnlyHost.ps1 latches the
// disconnect. Exercise both denials per transport with a fresh host each.
function checkDenials(op, fixture, events) {
    for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"]]) {
        const log = marker(op + status);
        const replies = runHost([read(1, op), read(2, op)], { ...fixture(status), TEST_MARKER: log });
        assert.deepEqual(replies, [
            { id: "1", ok: false, error: code },
            { id: "2", ok: false, error: "not_connected" },
        ], op + status);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
            ["connect", "verify", ...events, "disconnect"]);
    }
}

for (const [surface, op] of [
    ["proxy", "get_dlp_settings"], ["portal", "get_audit_overview"],
    // This getter replaces transport errors with an unavailable report. Captured denials must still disconnect.
    ["proxy", "get_dlp_alert_insights"],
    ["admin", "list_compliance_searches"], ["admin", "list_exchange_retention_policies"],
]) {
    test(`${op} disconnects after wrapped ${surface} denials`, () =>
        checkDenials(op, status => ({ TEST_STATUS: surface + status, TEST_STATUS_ALTERNATE: "1" }), ["read"]));
}

test("raw validation still wins when a getter returns a malformed result after catching a 404", () => {
    for (const [op, route, invalid, valid] of [
        [...journaling, { value: [] }, { VoicemailJournalingEnabled: false }],
        [...caseAdmins, [{ Id: "a", Type: [] }], []],
        ...aggregateRoutes.map(([op, route, field]) => [op, route, { [field]: [{ ResultStatus: "Failed" }] }, { [field]: [] }]),
        [...indicatorLimits, { variantLimits: { overallDefLimit: "2" } }, {}],
        ["list_role_definitions", "GetPurviewRoleDefinition", [{ DisplayName: "x", IsEnabled: "true", IsBuiltIn: false }], []],
        ...graphRoutes.map(([op, route]) => [op, route, { value: [{}] }, { value: [] }]),
        [connectorRoute[0], connectorRoute[1], connectorPage([{}]), connectorPage([])],
        ...proxyMetadataRoutes.map(([op, route, key]) => [op, route, { [key]: [{ Id: ["x"] }] }, { [key]: [] }]),
        ...filePlanRoutes.map(([op, route]) => [op, route, { value: [{ Name: "x", ReadOnly: [true] }] }, { value: [] }]),
        ["get_device_health", "GetPurviewDeviceUpdatedCountLast1Day", { Count: "1" }, { Count: 1 }],
        ["get_audit_overview", "GetAuditLogSearch", { totalCount: [0], pageResult: [] }, { totalCount: 0, pageResult: [] }],
        ["get_communication_compliance_overview", "GetCommunicationCompliancePolicy", { value: [{ IsSystemPolicy: "true" }] }, { value: [] }],
        ["get_ocr_settings", "GetPurviewOcrConfiguration", { ResultData: [{}] }, { ResultData: [{ Mode: "Enable", Enabled: true, IsOcrUsageBlocked: false }] }],
        ["list_data_connectors", "GetPurviewDataConnectorCatalog", { Results: [{}] }, { Results: [] }],
        ["list_administrative_units", "GetPurviewAdministrativeUnit", { value: [{}] }, { value: [] }],
    ]) {
        const replies = runHost([1, 2].map(id => request(id, op, op.startsWith("get_") ? {} : page)), {
            TEST_STATUS: "caught-404", TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify([invalid, valid]),
        });
        assert.deepEqual(replies.map(reply => reply.error), ["invalid_response", "not_found"], op);
    }
});

const rawRoutes = [
    [...journaling, '{"value":[{"VoicemailJournalingEnabled":false,"VoicemailJournalingEnabled":true}]}'],
    [...caseAdmins, '[{"Id":"fake-secret","Id":"a"}]'],
    ...aggregateRoutes.map(([op, route, field]) => [op, route, `{"${field}":[{"a":0,"a":1}]}`]),
    [...indicatorLimits, '{"variantLimits":{"overallDefLimit":0,"overallDefLimit":1}}'],
    ["list_role_definitions", "GetPurviewRoleDefinition", '[{"DisplayName":"Role","IsEnabled":1,"IsEnabled":true,"IsBuiltIn":false}]'],
    ...graphRoutes.map(([op, route]) => [op, route, '{"value":[{"id":"fake-secret","id":"x"}]}']),
    [connectorRoute[0], connectorRoute[1], '{"data":[],"hasNext":false,"total":-1,"total":0}'],
    ...proxyMetadataRoutes.map(([op, route, key]) => [op, route, `{"${key}":[{"Name":"fake-secret","Name":"Pilot"}]}`]),
    ...filePlanRoutes.map(([op, route]) => [op, route, '{"value":[{"Name":"Pilot","ReadOnly":0,"ReadOnly":false}]}']),
    ["get_device_health", "GetPurviewDeviceCountLast30Day", '{"Count":-1,"Count":0}'],
];

// A raw override is consumed once per route. Retry each operation immediately
// so a missed override or a poisoned session fails at the responsible route.
for (const [scenario, status, error, body] of [
    ["duplicate members", "200", "invalid_response", ([, , duplicate]) => duplicate],
    ["error envelopes", "200", "invalid_response", ([op]) => JSON.stringify({
        ...(op === connectorRoute[0] ? connectorPage([]) : { value: [] }), error: { message: "fake-secret" },
    })],
    ["HTTP 404", "404", "not_found", () => "fake-secret"],
]) {
    test(`sibling transports reject ${scenario} and recover on every route`, () => {
        const log = marker("raw-" + error + "-" + status + "-" + scenario);
        const overrides = Object.fromEntries(rawRoutes.map(row => [row[1], body(row)]));
        checkRecovery(rawRoutes.map(([op]) => op), error, {
            TEST_RAW_HTTP_JSON: JSON.stringify(overrides), TEST_HTTP_STATUS: status, TEST_MARKER: log,
        });
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify"]);
    });
}

for (const [op, route] of [caseAdmins, graphRoutes[0], proxyMetadataRoutes[0], connectorRoute]) {
    test(`${op} disconnects on sibling transport denials`, () => checkDenials(op, status => ({
        TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: "fake-secret" }), TEST_HTTP_STATUS: status,
    }), []));
}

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
