import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
    page, filePlanRoutes, proxyMetadataRoutes, graphRoutes, connectorRoute, connectorPage,
    journaling, caseAdmins, aggregateRoutes, indicatorLimits, wave21Lists, wave21Summaries,
    wave16Lists, wave16Status, request, marker, runHost,
} from "./host-fixture.mjs";

for (const operation of [...wave21Lists, ...wave21Summaries, ...wave16Lists, ...wave16Status, "list_communication_compliance_settings",
    "get_information_barrier_analytics_settings", "get_compliance_manager_tenant_filters", "get_insider_risk_settings", "list_insider_risk_policy_scoring_defaults",
    "get_insider_risk_onboarding_checklist", "get_data_security_overview", "get_dlp_settings",
    "get_records_management_settings", "get_dlp_alert_insights", "get_data_connector_status"]) {
    test(`${operation} maps proxy HTTP failures and preserves the session only after 404`, () => {
        const args = operation.startsWith("list_") ? page : {};
        for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
            const log = marker(`${operation}-proxy${status}`);
            const [first, second] = runHost([request(1, operation, args), request(2, operation, args)], {
                TEST_STATUS: `proxy${status}`, TEST_STATUS_ONCE: "1", TEST_MARKER: log,
            });
            assert.deepEqual(first, { id: "1", ok: false, error: code }, status);
            if (status === "404") {
                assert.equal(second.ok, true, status);
            } else {
                assert.deepEqual(second, { id: "2", ok: false, error: "not_connected" }, status);
            }
            assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
                ["connect", "verify", "read", status === "404" ? "read" : "disconnect"], status);
        }
    });
}

test("audit overview handles portal HTTP errors like proxy errors", () => {
    for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
        const [first, next] = runHost([1, 2].map(id => request(id, "get_audit_overview", {})), {
            TEST_STATUS: "portal" + status, TEST_STATUS_ONCE: "1",
        });
        assert.equal(first.error, code);
        if (status === "404") assert.equal(next.ok, true);
        else assert.equal(next.error, "not_connected");
    }
});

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

for (const [op, route, duplicate] of [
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
]) {
    const args = op.startsWith("get_") ? {} : page;
    const reads = [1, 2].map(id => request(id, op, args));
    test(`${op} rejects duplicate JSON members and error envelopes through the sibling transport`, () => {
        const empty = op === connectorRoute[0] ? connectorPage([]) : { value: [] };
        for (const body of [duplicate, JSON.stringify({ ...empty, error: { message: "fake-secret" } })]) {
            const [bad, next] = runHost(reads, { TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: body }) });
            assert.deepEqual(bad, { id: "1", ok: false, error: "invalid_response" });
            assert.equal(next.ok, true);
        }
    });
    test(`${op} maps HTTP errors and disconnects only on 401 or 403`, () => {
        for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
            const log = marker(op + status);
            const [first, next] = runHost(reads, {
                TEST_MARKER: log, TEST_RAW_HTTP_JSON: JSON.stringify({ [route]: "fake-secret" }), TEST_HTTP_STATUS: status,
            });
            assert.deepEqual(first, { id: "1", ok: false, error: code });
            if (status === "404") assert.equal(next.ok, true);
            else assert.equal(next.error, "not_connected");
            assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
                status === "404" ? ["connect", "verify"] : ["connect", "verify", "disconnect"]);
        }
    });
}
