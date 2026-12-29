import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { cpSync, mkdtempSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after } from "node:test";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { operator, stageFixture, cases } from "./fixture.mjs";

// Each node:test file runs in its own process with its own module, markers and bridge.
export const root = mkdtempSync(join(tmpdir(), "purview-fixture-"));
after(() => rmSync(root, { recursive: true, force: true }));
stageFixture(root);
const host = join(root, "mcp/bridge/ReadOnlyHost.ps1");
export const env = {
    ...process.env, ...operator, PURVIEW_MCP_AUTH: "browser", PURVIEW_MCP_PASSKEY_FILE: "",
};
export const [name, operation, page] = cases[0];
export const filePlanRoutes = [
    ["list_file_plan_authorities", "Get-FilePlanPropertyAuthority"],
    ["list_file_plan_categories", "Get-FilePlanPropertyCategory"],
    ["list_file_plan_citations", "Get-FilePlanPropertyCitation"],
    ["list_file_plan_reference_ids", "Get-FilePlanPropertyReferenceId"],
    ["list_file_plan_subcategories", "Get-FilePlanPropertySubCategory"],
];
export const proxyMetadataRoutes = [
    ["list_communication_compliance_notice_templates", "GetCommunicationComplianceNoticeTemplate", "value"],
    ["list_protection_compliance_policies", "GetProtectionCompliancePolicy", "ResultData"],
    ["list_insider_risk_tags", "GetInsiderRiskTag", "ResultData"],
];
export const graphRoutes = [
    ["list_subscribed_skus", "GetPurviewSubscribedSku", "skuPartNumber", "v1.0/subscribedSkus"],
    ["list_directory_roles", "GetPurviewDirectoryRole", "displayName", "v1.0/directoryRoles"],
    ["list_service_announcement_messages", "GetPurviewServiceAnnouncementMessage", "title", "v1.0/admin/serviceAnnouncement/messages"],
    ["list_conditional_access_policies", "GetPurviewConditionalAccessPolicy", "displayName", "beta/identity/conditionalAccess/policies"],
];
export const connectorRoute = ["list_mcas_app_connectors", "GetPurviewMcasAppConnector", "name"];
export const collectionRoutes = [...graphRoutes, connectorRoute];
export const connectorPage = data => ({ data, hasNext: false, total: data?.length ?? 0 });
export const journaling = ["get_transport_journaling_config", "Get-TransportConfig"];
export const caseAdmins = ["list_ediscovery_case_admins", "Get-eDiscoveryCaseAdmin"];
export const aggregateRoutes = [
    ["get_insider_risk_activity_aggregates", "GetPurviewInsiderRiskActivityAggregate", "sensitiveLabeledAggregates"],
    ["get_insider_risk_agent_risk_aggregates", "GetPurviewInsiderRiskAgentRiskAggregate", "agentRiskLevelAggregates"],
];
export const indicatorLimits = ["get_insider_risk_indicator_limits", "GetPurviewInsiderRiskIndicatorLimit"];
export const postureSummaries = [journaling, ...aggregateRoutes, indicatorLimits].map(([op]) => op);
export const metadataLists = [caseAdmins[0], "list_role_definitions", ...[...filePlanRoutes, ...proxyMetadataRoutes, ...collectionRoutes].map(([op]) => op)];
export const wave21Lists = ["list_data_connectors", "list_administrative_units"];
export const wave21Summaries = ["get_audit_overview", "get_communication_compliance_overview", "get_ocr_settings"];
export const wave16Lists = ["list_compliance_manager_regulation_templates", "list_dlp_edm_schemas", "list_ediscovery_role_mappings"];
export const wave16Status = ["get_insider_risk_tenant_status", "get_communication_compliance_service_settings"];

export const request = (id, op = operation, args = page) => ({ id: String(id), operation: op, args });
export const pwsh = process.env.PURVIEW_MCP_PWSH?.trim() || "pwsh";
export const pwshArgs = ["-NoProfile", "-NonInteractive", "-File", host];
export const marker = label => join(root, label + ".marker");

export function runHost(requests, overrides = {}) {
    const result = spawnSync(pwsh, pwshArgs, {
        input: requests.map(item => typeof item === "string" ? item : JSON.stringify(item)).join("\n") + "\n",
        encoding: "utf8",
        env: { ...env, ...overrides },
        timeout: 15_000,
    });
    assert.equal(result.status, 0);
    assert.equal(result.stderr, "");
    assert.doesNotMatch(result.stdout, /secret-cookie|fake-secret|private-argument/);
    const lines = result.stdout.trim().split(/\r?\n/);
    assert.equal(lines.length, requests.length);
    return lines.map(line => {
        assert.ok(Buffer.byteLength(line) + 1 <= 256 * 1024);
        const reply = JSON.parse(line);
        assert.deepEqual(Object.keys(reply).sort(), [reply.ok ? "data" : "error", "id", "ok"]);
        return reply;
    });
}

export const staged = join(root, "mcp");
for (const file of ["dist", "package.json"]) {
    cpSync(new URL("../" + file, import.meta.url), join(staged, file), { recursive: true });
}
// Resolve the SDK from the real checkout while using the staged bridge/module.
symlinkSync(fileURLToPath(new URL("../node_modules", import.meta.url)), join(staged, "node_modules"),
    process.platform === "win32" ? "junction" : "dir");

export async function withStdio(overrides, fn) {
    const client = new Client({ name: "offline-security", version: "1" });
    const transport = new StdioClientTransport({
        command: process.execPath,
        args: [join(staged, "dist/index.js")],
        env: { ...env, ...overrides },
        stderr: "pipe",
    });
    try {
        await client.connect(transport);
        transport.stderr?.resume();
        return await fn(client);
    } finally { await client.close(); }
}

export const call = (client, name, args) => client.callTool({ name, arguments: args });

export function wireResponses(operation, route, inputs) {
    const args = operation.startsWith("get_") ? {} : page;
    return runHost(inputs.map((_, i) => request(i + 1, operation, args)), {
        TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify(inputs),
    });
}

export function rejectWireResponses(operation, route, inputs) {
    const replies = wireResponses(operation, route, inputs);
    replies.forEach((reply, i) => assert.deepEqual(reply, { id: String(i + 1), ok: false, error: "invalid_response" },
        `${route} ${JSON.stringify(inputs[i])}`));
}

export const malformed = [[], 1, false, "text", null, {}];

export const invalidFlags = [[], [true], "[true]", "[1]", "true", "false", 0, 1, {}, null];
export const invalidCounts = [[], [1], "[1]", "1", true, false, {}, -1, 1.5, Number.MAX_SAFE_INTEGER + 1, null];
export const roleRow = { DisplayName: "Pilot", RoleIdentifier: { RoleId: "r1" }, IsEnabled: true, IsBuiltIn: false };
