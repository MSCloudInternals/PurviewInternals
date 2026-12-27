import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { chmodSync, cpSync, existsSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { after, test } from "node:test";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { createServer } from "../dist/index.js";
import { BridgeError, ReadOnlyBridge } from "../dist/bridge.js";
import { outputs } from "../dist/outputs.js";
import { operator, stageFixture, cases } from "./fixture.mjs";

const root = mkdtempSync(join(tmpdir(), "purview-fixture-"));
after(() => rmSync(root, { recursive: true, force: true }));
stageFixture(root);
const host = join(root, "mcp/bridge/ReadOnlyHost.ps1");
const key = join(root, "synthetic.passkey");
writeFileSync(key, "synthetic", { mode: 0o600 });
const env = {
    ...process.env, ...operator, PURVIEW_MCP_AUTH: "browser", PURVIEW_MCP_PASSKEY_FILE: "",
};
const [name, operation, page] = cases[0];
const filePlanRoutes = [
    ["list_file_plan_authorities", "Get-FilePlanPropertyAuthority"],
    ["list_file_plan_categories", "Get-FilePlanPropertyCategory"],
    ["list_file_plan_citations", "Get-FilePlanPropertyCitation"],
    ["list_file_plan_reference_ids", "Get-FilePlanPropertyReferenceId"],
    ["list_file_plan_subcategories", "Get-FilePlanPropertySubCategory"],
];
const proxyMetadataRoutes = [
    ["list_communication_compliance_notice_templates", "GetCommunicationComplianceNoticeTemplate", "value"],
    ["list_protection_compliance_policies", "GetProtectionCompliancePolicy", "ResultData"],
    ["list_insider_risk_tags", "GetInsiderRiskTag", "ResultData"],
];
const graphRoutes = [
    ["list_subscribed_skus", "GetPurviewSubscribedSku", "skuPartNumber", "v1.0/subscribedSkus"],
    ["list_directory_roles", "GetPurviewDirectoryRole", "displayName", "v1.0/directoryRoles"],
    ["list_service_announcement_messages", "GetPurviewServiceAnnouncementMessage", "title", "v1.0/admin/serviceAnnouncement/messages"],
    ["list_conditional_access_policies", "GetPurviewConditionalAccessPolicy", "displayName", "beta/identity/conditionalAccess/policies"],
];
const connectorRoute = ["list_mcas_app_connectors", "GetPurviewMcasAppConnector", "name"];
const collectionRoutes = [...graphRoutes, connectorRoute];
const connectorPage = data => ({ data, hasNext: false, total: data?.length ?? 0 });
const journaling = ["get_transport_journaling_config", "Get-TransportConfig"];
const caseAdmins = ["list_ediscovery_case_admins", "Get-eDiscoveryCaseAdmin"];
const aggregateRoutes = [
    ["get_insider_risk_activity_aggregates", "GetPurviewInsiderRiskActivityAggregate", "sensitiveLabeledAggregates"],
    ["get_insider_risk_agent_risk_aggregates", "GetPurviewInsiderRiskAgentRiskAggregate", "agentRiskLevelAggregates"],
];
const indicatorLimits = ["get_insider_risk_indicator_limits", "GetPurviewInsiderRiskIndicatorLimit"];
const postureSummaries = [journaling, ...aggregateRoutes, indicatorLimits].map(([op]) => op);
const metadataLists = [caseAdmins[0], "list_role_definitions", ...[...filePlanRoutes, ...proxyMetadataRoutes, ...collectionRoutes].map(([op]) => op)];
const wave21Lists = ["list_data_connectors", "list_administrative_units"];
const wave21Summaries = ["get_audit_overview", "get_communication_compliance_overview", "get_ocr_settings"];
const request = (id, op = operation, args = page) => ({ id: String(id), operation: op, args });
const pwsh = process.env.PURVIEW_MCP_PWSH?.trim() || "pwsh";
const pwshArgs = ["-NoProfile", "-NonInteractive", "-File", host];
const marker = label => join(root, label + ".marker");

function runHost(requests, overrides = {}) {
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

const staged = join(root, "mcp");
for (const file of ["dist", "package.json"]) {
    cpSync(new URL("../" + file, import.meta.url), join(staged, file), { recursive: true });
}
// Resolve the SDK from the real checkout while using the staged bridge/module.
symlinkSync(fileURLToPath(new URL("../node_modules", import.meta.url)), join(staged, "node_modules"),
    process.platform === "win32" ? "junction" : "dir");

async function withStdio(overrides, fn) {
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

const call = (client, name, args) => client.callTool({ name, arguments: args });

for (const mode of ["browser", "software-passkey", "sso"]) {
    test(`only child startup receives the ${mode} authentication deadline`, context => checkDeadline(context, mode));
}

async function checkDeadline(context, mode) {
    const deadlines = [];
    const originalSetTimeout = globalThis.setTimeout;
    context.mock.method(globalThis, "setTimeout", (callback, delay, ...args) => {
        deadlines.push(delay);
        return originalSetTimeout(callback, delay, ...args);
    });
    const bridge = new ReadOnlyBridge({ PURVIEW_MCP_AUTH: mode });
    const child = {
        stdin: {
            write(line, callback) {
                const { id } = JSON.parse(line);
                const pending = bridge.pending.get(id);
                clearTimeout(pending.timer);
                bridge.pending.delete(id);
                pending.resolve({ id, ok: true, data: [] });
                callback(null);
            },
        },
        kill() { },
    };
    context.mock.method(bridge, "start", () => {
        bridge.child = child;
        return child;
    });
    try {
        await bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
        await bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
        await bridge.invoke("list_dlp_sit_rule_packages", { page: 1, pageSize: 1 });
        await bridge.invoke("list_compliance_search_actions", { page: 1, pageSize: 1 });
        await bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
        assert.deepEqual(deadlines.slice(2), [120_000, 120_000, 60_000]);
        assert.ok(deadlines[0] > 350_000 && deadlines[0] <= 360_000);
        assert.ok(deadlines[1] > 50_000 && deadlines[1] <= 60_000);
    } finally {
        bridge.close();
    }
}

test("stopping the bridge cancels active and queued request timers", async (context) => {
    const bridge = new ReadOnlyBridge({ PURVIEW_MCP_AUTH: "browser" });
    const schedule = context.mock.method(globalThis, "setTimeout");
    const cancel = context.mock.method(globalThis, "clearTimeout");
    let cancelledOnKill;
    const child = {
        stdin: { write() {} },
        kill() { cancelledOnKill = new Set(cancel.mock.calls.map(call => call.arguments[0])); },
    };
    context.mock.method(bridge, "start", () => {
        bridge.child = child;
        return child;
    });
    const requests = Array.from({ length: 3 }, () => bridge.invoke(operation, page));
    const rejected = requests.map(pending => assert.rejects(pending, { code: "session_lost" }));
    try {
        assert.equal(bridge.pending.size, 1);
        assert.equal(bridge.waiting.size, 2);
        const timers = schedule.mock.calls.map(call => call.result);
        assert.equal(timers.length, 3);
        await bridge.close();
        await Promise.all(rejected);
        for (const timer of timers) {
            assert.ok(cancelledOnKill.has(timer));
        }
        assert.equal(bridge.pending.size, 0);
        assert.equal(bridge.waiting.size, 0);
    } finally {
        await bridge.close();
        await Promise.allSettled(rejected);
    }
});

test("cancelled browser sign-in kills its descendants and removes its private profile", { skip: process.platform !== "linux" }, async () => {
    const harness = mkdtempSync(join(tmpdir(), "purview-mcp-cancel-test-"));
    const browserPidFile = join(harness, "browser.pid");
    const profilePathFile = join(harness, "profile.path");
    const stub = join(harness, "pwsh");
    writeFileSync(stub, `#!/bin/sh\nprintf '%s' "$TMPDIR" > "$TEST_PROFILE_PATH_FILE"\n${JSON.stringify(process.execPath)} -e 'setInterval(() => {}, 1000)' &\nprintf '%s' "$!" > "$TEST_BROWSER_PID_FILE"\nwait\n`);
    chmodSync(stub, 0o700);
    const bridge = new ReadOnlyBridge({ ...process.env, PURVIEW_MCP_AUTH: "browser", PURVIEW_MCP_PWSH: "", PATH: `${harness}${delimiter}${process.env.PATH}`, TEST_BROWSER_PID_FILE: browserPidFile, TEST_PROFILE_PATH_FILE: profilePathFile });
    const cancel = new AbortController();
    try {
        const call = bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 }, cancel.signal);
        for (let attempt = 0; attempt < 100 && (!existsSync(browserPidFile) || !existsSync(profilePathFile)); attempt++) {
            await new Promise((resolve) => setTimeout(resolve, 20));
        }
        assert.ok(existsSync(browserPidFile) && existsSync(profilePathFile), "browser did not start");
        const browserPid = Number(readFileSync(browserPidFile, "utf8"));
        const profilePath = readFileSync(profilePathFile, "utf8");
        assert.ok(existsSync(profilePath));
        cancel.abort();
        await assert.rejects(call, (error) => error.code === "session_lost");
        for (let attempt = 0; attempt < 100 && existsSync(profilePath); attempt++) {
            await new Promise((resolve) => setTimeout(resolve, 20));
        }
        assert.equal(existsSync(profilePath), false);
        const processState = existsSync(`/proc/${browserPid}/stat`) ? readFileSync(`/proc/${browserPid}/stat`, "utf8").match(/\) ([A-Z]) /)?.[1] : undefined;
        assert.ok(!processState || processState === "Z", "browser descendant was left running");
    } finally {
        bridge.close();
        rmSync(harness, { recursive: true, force: true });
    }
});

test("stdio shutdown waits for browser sign-in cleanup", { skip: process.platform !== "linux", timeout: 15_000 }, async () => {
    const harness = mkdtempSync(join(tmpdir(), "purview-mcp-shutdown-test-"));
    const browserPidFile = join(harness, "browser.pid");
    const profilePathFile = join(harness, "profile.path");
    const stub = join(harness, "pwsh");
    writeFileSync(stub, `#!/bin/sh\nprintf '%s' "$TMPDIR" > "$TEST_PROFILE_PATH_FILE"\n${JSON.stringify(process.execPath)} -e 'setInterval(() => {}, 1000)' &\nprintf '%s' "$!" > "$TEST_BROWSER_PID_FILE"\nwait\n`);
    chmodSync(stub, 0o700);
    const entrypoint = fileURLToPath(new URL("../dist/index.js", import.meta.url));
    const server = spawn(process.execPath, [entrypoint], {
        env: { ...process.env, PURVIEW_MCP_AUTH: "browser", PURVIEW_MCP_PWSH: "", PATH: `${harness}${delimiter}${process.env.PATH}`, TEST_BROWSER_PID_FILE: browserPidFile, TEST_PROFILE_PATH_FILE: profilePathFile },
        stdio: ["pipe", "pipe", "pipe"],
    });
    server.stderr.resume();
    server.stdout.resume();
    try {
        server.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "shutdown-test", version: "1.0.0" } } }) + "\n");
        server.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n");
        server.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "purview_list_sensitivity_labels", arguments: { page: 1, pageSize: 1 } } }) + "\n");
        for (let attempt = 0; attempt < 200 && (!existsSync(browserPidFile) || !existsSync(profilePathFile)); attempt++) {
            await new Promise((resolve) => setTimeout(resolve, 20));
        }
        assert.ok(existsSync(browserPidFile) && existsSync(profilePathFile), "sign-in did not start");
        const browserPid = Number(readFileSync(browserPidFile, "utf8"));
        const profilePath = readFileSync(profilePathFile, "utf8");
        assert.ok(existsSync(profilePath));
        const stopped = new Promise((resolve) => server.once("close", resolve));
        server.kill("SIGTERM");
        await stopped;
        assert.equal(existsSync(profilePath), false, "server exited before private profile cleanup");
        const processState = existsSync(`/proc/${browserPid}/stat`) ? readFileSync(`/proc/${browserPid}/stat`, "utf8").match(/\) ([A-Z]) /)?.[1] : undefined;
        assert.ok(!processState || processState === "Z", "browser descendant was left running");
    } finally {
        if (server.exitCode === null) server.kill("SIGKILL");
        rmSync(harness, { recursive: true, force: true });
    }
});

test("closed bridge rejects both in-flight and queued calls", async () => {
    const bridge = new ReadOnlyBridge({ ...process.env, PURVIEW_MCP_AUTH: "", PURVIEW_MCP_PASSKEY_FILE: "" });
    const first = bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
    const queued = bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
    await new Promise((resolve) => setImmediate(resolve));
    bridge.close();
    await assert.rejects(first, (error) => error.code === "session_lost");
    await assert.rejects(queued, (error) => error.code === "session_lost");
    await assert.rejects(bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 }), (error) => error.code === "session_lost");
});

test("bridge bounds outstanding requests and skips cancelled queued work", async () => {
    const env = { ...process.env, PURVIEW_MCP_AUTH: "", PURVIEW_MCP_PASSKEY_FILE: "" };
    const bridge = new ReadOnlyBridge(env);
    const calls = Array.from({ length: 8 }, () => bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 }));
    await assert.rejects(bridge.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 }), (error) => error.code === "server_busy");
    bridge.close();
    const results = await Promise.allSettled(calls);
    assert.ok(results.every((result) => result.status === "rejected" && result.reason.code === "session_lost"));

    const second = new ReadOnlyBridge(env);
    const first = second.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 });
    const cancel = new AbortController();
    const queued = second.invoke("list_sensitivity_labels", { page: 1, pageSize: 1 }, cancel.signal);
    cancel.abort();
    await assert.rejects(queued, (error) => error.code === "request_cancelled");
    await assert.rejects(first, (error) => error.code === "not_connected");
    second.close();
});

test("queued work expires during sign-in without dispatch or killing the active request", async context => {
    const original = globalThis.setTimeout;
    context.mock.method(globalThis, "setTimeout", (callback, delay, ...args) =>
        original(callback, delay === 60_000 ? 30 : delay, ...args));
    const bridge = new ReadOnlyBridge({ PURVIEW_MCP_AUTH: "browser" });
    let writes = 0;
    const child = { stdin: { write() { writes++; } }, kill() {} };
    context.mock.method(bridge, "start", () => (bridge.child = child));
    const first = bridge.invoke("list_sensitivity_labels", {});
    try {
        const start = Date.now();
        await assert.rejects(bridge.invoke("list_alert_policies", {}), { code: "session_timed_out" });
        assert.ok(Date.now() - start < 1000);
        assert.equal(writes, 1);
        assert.equal(bridge.pending.size, 1);
        assert.equal(bridge.waiting.size, 0);
    } finally {
        await bridge.close();
        await assert.rejects(first, { code: "session_lost" });
    }
});

test("PowerShell executable override uses a literal path and preserves SSO temp settings", { skip: process.platform === "win32" }, async () => {
    const executable = join(root, "custom pwsh; test");
    writeFileSync(executable, [
        "#!/bin/sh",
        'test "$TMPDIR" = "$EXPECTED_TMPDIR" || exit 1',
        'read -r request',
        'printf \'%s\\n\' \'{"id":"1","ok":true,"data":[]}\'',
        'read -r request',
        "",
    ].join("\n"), { mode: 0o700 });
    const bridge = new ReadOnlyBridge({
        PURVIEW_MCP_AUTH: "sso",
        PURVIEW_MCP_PWSH: `  ${executable}  `,
        TMPDIR: root,
        EXPECTED_TMPDIR: root,
    });
    try {
        assert.deepEqual(await bridge.invoke("list_sensitivity_labels", page), []);
    } finally {
        await bridge.close();
    }
});

test("child output must be a single matching response with a known error shape", { skip: process.platform !== "linux" }, async () => {
    const dir = mkdtempSync(join(tmpdir(), "purview-protocol-"));
    try {
        writeFileSync(join(dir, "pwsh"), '#!/bin/sh\nread -r request\nprintf "%s\\n" "$REPLY_LINE"\nsleep 10\n', { mode: 0o700 });
        for (const line of ["", "auth noise", '{"id":"99","ok":true,"data":[]}', '{"id":"1","ok":false,"error":"unknown"}',
            '{"id":"1","ok":true,"data":[],"extra":1}', '{"id":"1","ok":false}', '{"id":"1","ok":true}']) {
            const bridge = new ReadOnlyBridge({ PATH: dir + delimiter + process.env.PATH, REPLY_LINE: line });
            try {
                await assert.rejects(bridge.invoke("list_sensitivity_labels", {}), { code: "session_lost" });
            } finally { await bridge.close(); }
        }
    } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("PowerShell independently rejects invalid framing, operations and arguments", () => {
    const inputs = [
        ["{}", "invalid_request"],
        ['{"id":"1","id":"2","operation":"get_audit_status","args":{}}', "invalid_request"],
        ['{"id":"1","operation":"get_audit_status","args":{},"extra":true}', "invalid_request"],
        ['{"ID":"1","operation":"get_audit_status","args":{}}', "invalid_request"],
        [JSON.stringify(request(1)).padEnd(8193), "invalid_request"],
        [request(1, ["get_audit_status"], {}), "invalid_request"],
        [request(1, "LIST_SENSITIVITY_LABELS"), "operation_not_allowed"],
        [request(1, "Connect-PurviewPortal", {}), "operation_not_allowed"],
        [request(1, operation, { ...page, tenantId: "private-argument" }), "invalid_arguments"],
        [request(1, operation, { Page: 1, pageSize: 1 }), "invalid_arguments"],
        [request(1, operation, { page: 0, pageSize: 51 }), "invalid_arguments"],
        [request(1, operation, { page: 1, pageSize: 1.5 }), "invalid_arguments"],
        [request(1, "get_audit_status", { page: 1 }), "invalid_arguments"],
        [request(1, "search_activity_explorer", { days: 31, pageSize: 1 }), "invalid_arguments"],
        [request(1, "list_dlp_rules", { ...page, policy: "x".repeat(161) }), "invalid_arguments"],
        [request(1, "list_retention_rules", { ...page, policy: [] }), "invalid_arguments"],
        [request(1, "list_sensitive_information_types", { ...page, nameContains: "" }), "invalid_arguments"],
        [request(1, "list_alert_policies", { ...page, enabledOnly: "false" }), "invalid_arguments"],
        [request(1, "list_alert_policies", { ...page, severity: "high" }), "invalid_arguments"],
    ];
    const log = marker("bad-input");
    const output = runHost(inputs.map(([input]) => input), { TEST_MARKER: log });
    assert.deepEqual(output.map(result => result.error), inputs.map(([, error]) => error));
    assert.equal(existsSync(log), false);
});

test("all 100 tools advertise strict schemas and return bounded projections in two fresh sessions", async () => {
    for (let pass = 0; pass < 2; pass++) {
        await withStdio({}, async client => {
            const { tools } = await client.listTools();
            assert.deepEqual(tools.map(tool => tool.name).sort(), cases.map(([name]) => name).sort());
            for (const tool of tools) {
                assert.deepEqual(tool.annotations, { readOnlyHint: true, destructiveHint: false, openWorldHint: true });
                assert.equal(tool.inputSchema.additionalProperties, false);
                assert.equal(tool.outputSchema.additionalProperties, false);
            }
            for (const [name, operation, args] of cases) {
                const invalid = await call(client, name, { ...args, "private-argument": "fake-secret" });
                assert.deepEqual(invalid.content, [{ type: "text", text: "invalid_arguments" }], name);
                const result = await call(client, name, args);
                assert.ok(!result.isError, `${name} ${result.content[0].text}`);
                assert.deepEqual(JSON.parse(result.content[0].text), result.structuredContent);
                assert.doesNotMatch(JSON.stringify(result), /secret-cookie|fake-secret|"Raw"|"Token"|"WaterMark"/);
                const { items, limitReached } = result.structuredContent;
                if (args.pageSize) {
                    assert.equal(items.length, 1);
                    assert.equal(limitReached, true);
                }
                if (operation === "list_sensitive_information_types") assert.equal(items[0].name, "Type [literal]");
                if (operation === "list_alert_policies") assert.equal(items[0].name, "High");
                if ("policy" in args) assert.equal(items[0].policy, "policy-id");
                if (operation === "list_retention_events") assert.deepEqual(items[0], {
                    id: "event-1", name: "Contract expired", eventType: "Contract",
                    eventStatus: "Completed", created: "2026-12-01T12:00:00.0000000+00:00",
                });
                if (operation === "list_file_plan_departments") assert.deepEqual(items[0], {
                    id: "department-1", name: "Finance", description: "d".repeat(500),
                });
                if (operation === "list_devices") assert.equal(items[0].name, "device-2");
                if (operation === "list_sensitivity_labels") assert.equal(items[0].name.length, 500);
                if (operation === "get_audit_status") assert.deepEqual(items, { enabled: false });
                if (operation === "get_compliance_posture") {
                    assert.deepEqual(items, { scorePercentage: 55.34, premiumRegulationCount: 3 });
                }
                if (operation === "get_tenant_posture") assert.deepEqual(items, {
                    informationProtectionEnabled: true, sharePointAipEnabled: true, sharePointPdfLabelingEnabled: false,
                    endpointDlpMachineCount: 42, endpointDlpLogCollectionEnabled: false, purviewForAiEnabled: true,
                });
            }
        });
    }
});

for (const name of ["purview_list_dlp_rules", "purview_list_retention_rules",
    "purview_list_auto_sensitivity_label_rules", "purview_list_app_retention_rules", "purview_list_supervisory_review_rules", "purview_list_case_hold_rules"]) {
    test(`${name} keeps rule identifiers distinct from policy references`, async () => {
        await withStdio({}, async client => {
            const shared = await call(client, name, { page: 1, pageSize: 5, policy: "policy-id" });
            assert.ok(!shared.isError);
            assert.deepEqual(shared.structuredContent.items.map(({ id, policy }) => [id, policy]),
                [["r1", "policy-id"], ["r2", "policy-id"]]);

            const policyGuid = "33333333-3333-3333-3333-333333333333";
            const guidOnly = await call(client, name, { ...page, pageSize: 5, policy: policyGuid });
            assert.ok(!guidOnly.isError);
            assert.deepEqual(guidOnly.structuredContent.items.map(({ name, id, policy }) => [name, id, policy]),
                [["Third rule", "r3", policyGuid], ["Rule with blank fields", "r4", policyGuid]]);

            const noId = await call(client, name, { ...page, policy: "other-policy-id" });
            assert.ok(!noId.isError);
            assert.deepEqual(noId.structuredContent.items.map(({ id, policy }) => [id, policy]), [[null, "other-policy-id"]]);
        });
    });
}

test("both validation layers reject invalid arguments for the new tools before sign-in", async () => {
    const filters = [
        ["list_compliance_searches", "case", 160],
        ["list_compliance_search_actions", "searchName", 160],
        ["list_compliance_cases", "status", 64],
        ["list_auto_sensitivity_label_rules", "policy", 160],
        ["list_app_retention_rules", "policy", 160],
        ["list_supervisory_review_rules", "policy", 160],
        ["list_management_roles", "roleType", 160],
        ["list_case_hold_rules", "policy", 160],
        ["list_compliance_manager_assessments", "regulationName", 160],
        ["list_compliance_manager_assessments", "groupName", 160],
        ["list_compliance_manager_improvement_actions", "serviceName", 160],
        ["list_compliance_manager_improvement_actions", "actionStatus", 64],
        ["list_management_role_assignments", "role", 160],
        ["list_device_configuration_policies", "identity", 160],
        ["list_device_configuration_policies", "name", 160],
    ];
    const invalid = filters.flatMap(([operation, key, max]) => [null, 1, [], {}, "", "x".repeat(max + 1), "😀".repeat(max / 2) + "x"].map(
        value => [operation, { ...page, [key]: value }],
    ));
    for (const action of [null, ["Export"], "export", "Remove"]) {
        invalid.push(["list_compliance_search_actions", { ...page, action }]);
    }
    invalid.push(["list_compliance_searches", { ...page, Case: "Requested case" }],
        ["list_compliance_cases", { ...page, case: "Requested case" }],
        ["list_audit_log_retention_policies", { ...page, raw: true }],
        ["list_audit_log_retention_policies", { page: 11, pageSize: 1 }]);
    invalid.push(["get_insider_risk_tenant_status", page], ["get_communication_compliance_service_settings", page]);
    for (const operation of [...metadataLists, "list_compliance_manager_regulation_templates", "list_dlp_edm_schemas",
        "list_ediscovery_role_mappings", "list_dlp_keyword_dictionaries", "list_app_retention_policies", "list_app_retention_rules",
        "list_hold_compliance_policies", "list_supervisory_review_policies", "list_role_groups",
        "list_exchange_retention_policies", "list_exchange_retention_tags", "list_journal_rules", "list_management_roles",
        "list_supervisory_review_rules", "list_retention_events", "list_file_plan_departments", "list_entra_roles",
        "list_compliance_manager_assessments", "list_compliance_manager_improvement_actions",
        "list_management_role_assignments", "list_role_assignment_policies", "list_case_hold_rules"]) {
        invalid.push([operation, { page: 0, pageSize: 1 }], [operation, { page: 1, pageSize: 51 }],
            [operation, { ...page, raw: true }]);
    }
    invalid.push(["get_tenant_context", page], ["get_admin_audit_log_config", page],
        ["list_entra_roles", { ...page, AssignedOnly: true }],
        ...[null, "true", 1, []].map(assignedOnly => ["list_entra_roles", { ...page, assignedOnly }]),
        ["list_management_roles", { ...page, RoleType: "Audit" }],
        ["list_exchange_retention_tags", { ...page, roleType: "Audit" }]);
    for (const args of [{}, { limit: 0 }, { limit: 51 }, { limit: [1] }, { offset: 1 }, { ...page, limit: 1 },
        { ...page, offset: 1 }, ...[-1, 499, 1.5, null, [1], "0"].map(offset => ({ limit: 2, offset }))]) {
        invalid.push(["list_device_configuration_policies", args], ["list_communication_compliance_settings", args],
            ["list_dlp_sit_rule_packages", args], ...[...wave21Lists, ...metadataLists].map(op => [op, args]));
    }
    for (const op of [...postureSummaries, "get_device_health", ...wave21Summaries, "get_information_barrier_analytics_settings", "get_compliance_manager_tenant_filters",
        "get_insider_risk_settings", "get_dlp_settings", "get_records_management_settings", "get_dlp_alert_insights", "get_data_connector_status"]) {
        invalid.push([op, { raw: true }]);
    }
    const hostLog = marker("new-invalid-host");
    const replies = runHost(invalid.map(([op, args], index) => request(index + 1, op, args)), { TEST_MARKER: hostLog });
    assert.ok(replies.every(reply => !reply.ok && reply.error === "invalid_arguments"));
    assert.equal(existsSync(hostLog), false);
    const mcpLog = marker("new-invalid-mcp");
    await withStdio({ TEST_MARKER: mcpLog }, async client => {
        for (const [op, args] of invalid) {
            const reply = await call(client, `purview_${op}`, args);
            assert.equal(reply.isError, true);
            assert.deepEqual(reply.content, [{ type: "text", text: "invalid_arguments" }]);
        }
    });
    assert.equal(existsSync(mcpLog), false);
});

for (const operation of ["list_app_retention_rules", "list_supervisory_review_rules"]) {
    test(`${operation} caps policy length at 160 UTF-16 code units in both validation layers`, async () => {
        const input = length => ({ ...page, policy: "😀".repeat(length) });
        const [valid, invalid] = runHost([request(1, operation, input(80)), request(2, operation, input(81))]);
        assert.deepEqual(valid.data, []);
        assert.equal(invalid.error, "invalid_arguments");

        const invocations = [];
        const server = createServer({ invoke: async (op, args) => {
            invocations.push([op, args]);
            return [];
        } });
        const client = new Client({ name: "policy-length", version: "1" });
        const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
        try {
            await server.connect(serverTransport);
            await client.connect(clientTransport);
            const accepted = await call(client, `purview_${operation}`, input(80));
            assert.deepEqual(accepted.structuredContent, { items: [], limitReached: false });
            const rejected = await call(client, `purview_${operation}`, input(81));
            assert.equal(rejected.isError, true);
            assert.deepEqual(invocations, [[operation, input(80)]]);
        } finally {
            await client.close();
            await server.close();
        }
    });
}

test("roleType accepts 160 UTF-16 code units and rejects 162 before the read", async () => {
    const operation = "list_management_roles";
    const input = length => ({ ...page, roleType: "😀".repeat(length) });
    const [valid, invalid] = runHost([request(1, operation, input(80)), request(2, operation, input(81))]);
    assert.deepEqual(valid.data, []);
    assert.equal(invalid.error, "invalid_arguments");

    const log = marker("role-type-length");
    await withStdio({ TEST_MARKER: log }, async client => {
        const rejected = await call(client, `purview_${operation}`, input(81));
        assert.equal(rejected.isError, true);
        assert.deepEqual(rejected.content, [{ type: "text", text: "invalid_arguments" }]);
        assert.equal(existsSync(log), false);
        const accepted = await call(client, `purview_${operation}`, input(80));
        assert.deepEqual(accepted.structuredContent, { items: [], limitReached: false });
    });
});

test("Exchange retention projections count tag links and use resource-specific identifiers", async () => {
    await withStdio({}, async client => {
        const policies = await call(client, "purview_list_exchange_retention_policies", { ...page, pageSize: 10 });
        assert.deepEqual(policies.structuredContent, {
            items: [
                { name: "Exchange policy", id: "policy-id", isDefault: true, tagCount: 2 },
                { name: "GUID policy", id: "33333333-3333-3333-3333-333333333333", isDefault: false, tagCount: 0 },
                { name: "Unrelated IDs", id: null, isDefault: null, tagCount: 0 },
                { name: "Missing tag links", id: "exchange-id", isDefault: null, tagCount: null },
                { name: "Boolean tag links", id: null, isDefault: null, tagCount: null },
                { name: "Numeric tag links", id: null, isDefault: null, tagCount: null },
                { name: "String tag links", id: null, isDefault: null, tagCount: null },
            ],
            limitReached: false,
        });
        const tags = await call(client, "purview_list_exchange_retention_tags", page);
        assert.deepEqual(tags.structuredContent, {
            items: [{
                name: "Retention tag", id: "tag-id", type: "All", retentionAction: "MoveToArchive",
                ageLimitForRetention: "365.00:00:00", retentionEnabled: false,
            }],
            limitReached: true,
        });
    });
});

test("journal rules paginate the nested records and project only rule fields", async () => {
    await withStdio({}, async client => {
        const expected = [
            { name: "Journal rule", id: "journal-id", journalEmailAddress: "journal@example.test", scope: "Global", enabled: true },
            { name: "Second rule", id: "exchange-rule-id", journalEmailAddress: null, scope: "External", enabled: false },
        ];
        for (const [index, item] of expected.entries()) {
            const result = await call(client, "purview_list_journal_rules", { ...page, page: index + 1 });
            assert.deepEqual(result.structuredContent, { items: [item], limitReached: true });
        }
        const pastEnd = await call(client, "purview_list_journal_rules", { ...page, page: 3 });
        assert.deepEqual(pastEnd.structuredContent, { items: [], limitReached: false });
    });
});

test("journal rules require one wrapper with an array or null JournalRules property", () => {
    const read = value => runHost([request(1, "list_journal_rules")], {
        TEST_JOURNAL_JSON: JSON.stringify(value),
    })[0];
    for (const value of [[], [{ JournalRules: [] }, { JournalRules: [] }], "fake-secret", {},
        { JournalRules: "fake-secret" }, { JournalRules: false }, { JournalRules: 123 },
        { JournalRules: { Name: "Scalar object" } }]) {
        assert.equal(read(value).error, "invalid_response", JSON.stringify(value));
    }
    for (const JournalRules of [null, []]) assert.deepEqual(read({ JournalRules }).data, []);
});

test("journal rules reject scalar raw responses even when the normalized rules array is empty", () => {
    const read = rawRules => runHost([request(1, "list_journal_rules")], {
        TEST_JOURNAL_JSON: JSON.stringify({ JournalRules: [], Raw: { JournalRules: rawRules } }),
    })[0];
    for (const value of [123, "scalar", false]) assert.equal(read(value).error, "invalid_response");
    for (const value of [[], { value: [] }, null]) assert.deepEqual(read(value).data, []);
});

test("management roles forward the role type and truncate descriptions without splitting surrogate pairs", async () => {
    await withStdio({}, async client => {
        const filtered = await call(client, "purview_list_management_roles", { ...page, pageSize: 5, roleType: "Audit" });
        assert.deepEqual(filtered.structuredContent, {
            items: [{ name: "Audit role", id: "audit-role-id", roleType: "Audit", description: null }],
            limitReached: false,
        });
        const unfiltered = await call(client, "purview_list_management_roles", page);
        assert.deepEqual(unfiltered.structuredContent, {
            items: [{ name: "Review role", id: "role-id", roleType: "Review", description: "d".repeat(499) }],
            limitReached: true,
        });
    });
});

test("management roles fall back to UnrestrictedName with or without a role ID", async () => {
    await withStdio({}, async client => {
        const result = await call(client, "purview_list_management_roles", { page: 2, pageSize: 2 });
        assert.deepEqual(result.structuredContent, {
            items: [
                { name: "Audit reviewer", id: "r1", roleType: null, description: null },
                { name: "Other reviewer", id: null, roleType: null, description: null },
            ],
            limitReached: true,
        });
    });
});

test("new list tools forward filters and expose only bounded summary fields", async () => {
    const createdTime = "2025-01-01T00:00:00.0000000+00:00";
    const expected = {
        list_audit_log_retention_policies: {
            name: "Audit policy", id: "audit", retentionDuration: "d".repeat(500), priority: 7, enabled: false,
        },
        list_compliance_searches: {
            name: "Requested search", id: "search", status: "s".repeat(500), caseName: "Requested case", createdTime,
        },
        list_compliance_search_actions: {
            name: "Export", id: "export", searchName: "Requested search", action: "Export", status: "s".repeat(500), createdTime,
        },
        list_compliance_cases: {
            name: "Requested case", id: "case", status: "Active", caseType: "c".repeat(500), createdTime,
        },
        list_auto_sensitivity_label_rules: {
            name: "First rule", id: "r1", policy: "policy-id", mode: "m".repeat(500), enabled: false,
        },
    };
    await withStdio({}, async client => {
        for (const [name, op, args] of cases.filter(([, op]) => Object.hasOwn(expected, op))) {
            const reply = await call(client, name, args);
            assert.ok(!reply.isError, `${name} ${reply.content[0].text}`);
            assert.deepEqual(reply.structuredContent, { items: [expected[op]], limitReached: true });
            assert.deepEqual(JSON.parse(reply.content[0].text), reply.structuredContent);
        }
    });
});

test("audit and compliance lists project alternate names, IDs and action types", async () => {
    const expected = {
        list_audit_log_retention_policies: {
            name: "Legacy audit", id: "44444444-4444-4444-4444-444444444444", retentionDuration: null, priority: null, enabled: null,
        },
        list_compliance_searches: {
            name: "Legacy search", id: "legacy-search", status: null, caseName: "Requested case", createdTime: null,
        },
        list_compliance_search_actions: {
            name: "Legacy export", id: "legacy-export", searchName: "Requested search", action: "Export", status: null, createdTime: null,
        },
        list_compliance_cases: {
            name: "Legacy case", id: "legacy-case", status: "Active", caseType: null, createdTime: null,
        },
    };
    await withStdio({}, async client => {
        for (const [name, operation, args] of cases.filter(([, operation]) => Object.hasOwn(expected, operation))) {
            const reply = await call(client, name, { ...args, pageSize: 2 });
            assert.ok(!reply.isError, `${name} ${reply.content[0].text}`);
            assert.equal(reply.structuredContent.items.length, 2);
            assert.deepEqual(reply.structuredContent.items[1], expected[operation]);
        }
    });
});

test("keyword dictionaries, policies and role groups retain bounded fields and alternate identifiers", async () => {
    await withStdio({}, async client => {
        const read = async operation => {
            const reply = await call(client, `purview_${operation}`, { ...page, pageSize: 6 });
            assert.ok(!reply.isError, `${operation} ${reply.content[0].text}`);
            return reply.structuredContent;
        };
        assert.deepEqual(await read("list_dlp_keyword_dictionaries"), {
            items: [
                { name: "Dictionary", id: "dictionary", description: "d".repeat(499) },
                { name: "Legacy dictionary", id: "legacy-dictionary", description: null },
                { name: "Exchange dictionary", id: "exchange-dictionary", description: null },
                { name: "sample", id: "imm", description: null },
                { name: null, id: "imm", description: null },
            ],
            limitReached: false,
        });
        for (const [operation, name] of [
            ["list_app_retention_policies", "App retention"],
            ["list_hold_compliance_policies", "Hold compliance"],
            ["list_supervisory_review_policies", "Supervisory review"],
        ]) {
            assert.deepEqual(await read(operation), {
                items: [
                    { name, id: "policy", mode: "Enforce", enabled: true },
                    { name: `Legacy ${name}`, id: "legacy-policy", mode: null, enabled: false },
                    { name: "GUID policy", id: "policy-guid", mode: null, enabled: null },
                    { name: "Immutable policy", id: "immutable-policy", mode: null, enabled: null },
                    { name: "No policy ID", id: null, mode: null, enabled: null },
                ],
                limitReached: false,
            });
        }
        assert.deepEqual(await read("list_role_groups"), {
            items: [
                { name: "Role group", id: "role", isBuiltIn: true, isEnabled: false, roleCount: 0 },
                { name: "Legacy role group", id: "legacy-role", isBuiltIn: null, isEnabled: true, roleCount: 2 },
                { name: "Missing roles", id: null, isBuiltIn: null, isEnabled: null, roleCount: 0 },
                { name: "Absent roles", id: null, isBuiltIn: null, isEnabled: null, roleCount: 0 },
            ],
            limitReached: false,
        });
    });
});

test("tenant context projects one bounded object and rejects missing or malformed records", () => {
    const read = overrides => runHost([request(1, "get_tenant_context", {})], overrides)[0];
    assert.deepEqual(read().data, {
        environmentName: "Production", orgId: operator.PURVIEW_MCP_TENANT_ID, geoRegion: "NAM", dataCenter: "dc",
    });
    for (const TEST_DATA of ["empty", "malformed"]) {
        assert.equal(read({ TEST_DATA }).error, "invalid_response");
    }
});

test("tenant context rejects transport-decoded JSON scalars", () => {
    for (const value of ["garbage", 123, false]) {
        const [reply] = runHost([request(1, "get_tenant_context", {})], {
            TEST_TENANT_CONTEXT_JSON: JSON.stringify(value),
        });
        assert.equal(reply.error, "invalid_response", JSON.stringify(value));
    }
});

test("Entra role filtering forwards the switch and omits member identities", async () => {
    await withStdio({}, async client => {
        const name = "purview_list_entra_roles";
        const assigned = await call(client, name, { ...page, assignedOnly: true });
        assert.ok(!assigned.isError);
        assert.deepEqual(assigned.structuredContent, {
            items: [{
                id: "role-1", displayName: "Audit reader", templateId: "template-1",
                isAssigned: true, memberCount: 1, description: "Reads audit data",
            }],
            limitReached: true,
        });
        assert.doesNotMatch(JSON.stringify(assigned), /private-user-id|private-member@example\.test|MemberNames|Members|Raw/);
        const all = await call(client, name, { ...page, assignedOnly: false });
        assert.equal(all.structuredContent.items[0].isAssigned, false);
        const second = await call(client, name, { ...page, page: 2 });
        assert.deepEqual(second.structuredContent.items, assigned.structuredContent.items);
    });
});

test("Entra role summaries omit stringified structured metadata", async () => {
    const fields = { Name: "displayName", Id: "id", TemplateId: "templateId", Description: "description" };
    const raw = { Name: "Audit reader", Id: "role-1", TemplateId: " template-1 ", Description: "Reads audit data" };
    const expected = {
        displayName: raw.Name, id: raw.Id, templateId: "template-1", description: raw.Description,
        isAssigned: false, memberCount: 0,
    };
    for (const [field, projected] of Object.entries(fields)) {
        const input = { ...raw, [field]: { UserName: "person@example.test" } };
        await withStdio({ TEST_ENTRA_ROLE_RAW_JSON: JSON.stringify(input) }, async client => {
            const reply = await call(client, "purview_list_entra_roles", page);
            assert.ok(!reply.isError, field);
            assert.deepEqual(reply.structuredContent.items, [{ ...expected, [projected]: null }]);
            assert.doesNotMatch(JSON.stringify(reply), /person@example\.test|UserName/);
        });
    }
});

test("Entra role summaries reject malformed raw membership with or without the assignment filter", async () => {
    for (const Users of [false, [false], "user", 1, { Id: "user" }, ["user"], [1]]) {
        const raw = { Name: "Audit reader", Users };
        await withStdio({ TEST_ENTRA_ROLE_RAW_JSON: JSON.stringify(raw) }, async client => {
            for (const args of [page, { ...page, assignedOnly: true }]) {
                const reply = await call(client, "purview_list_entra_roles", args);
                assert.equal(reply.isError, true, JSON.stringify(Users));
                assert.deepEqual(reply.content, [{ type: "text", text: "invalid_response" }]);
                assert.equal(reply.structuredContent, undefined);
            }
        });
    }
});

test("Entra role summaries validate membership when raw data is absent", () => {
    const read = summary => runHost([request(1, "list_entra_roles")], {
        TEST_ENTRA_ROLE_SUMMARY_JSON: JSON.stringify({ DisplayName: "Audit reader", ...summary }),
    })[0];
    for (const summary of [
        { Members: false }, { Members: [false] }, { Members: [], MemberCount: 1 },
        { IsAssigned: true, MemberCount: 0 }, { IsAssigned: false, Members: [{}] },
        { IsAssigned: "yes" }, { MemberCount: [] },
    ]) {
        assert.equal(read(summary).error, "invalid_response", JSON.stringify(summary));
    }
    assert.deepEqual(read({ Members: [null, {}] }).data, [{
        displayName: "Audit reader", id: null, templateId: null, description: null, memberCount: 1, isAssigned: true,
    }]);
});

test("retention event and supervisory rule projections skip invalid primary values", async () => {
    await withStdio({}, async client => {
        const events = await call(client, "purview_list_retention_events", { ...page, pageSize: 2 });
        assert.deepEqual(events.structuredContent.items.map(({ created }) => created),
            ["2026-12-01T12:00:00.0000000+00:00", "2026-12-02T12:00:00.0000000+00:00"]);
        const rules = await call(client, "purview_list_supervisory_review_rules", { ...page, policy: "policy-id" });
        assert.equal(rules.structuredContent.items[0].enabled, true);
    });
});

test("admin audit log config rejects transport-decoded JSON scalars", async () => {
    for (const value of ["garbage", 123, false, null]) {
        await withStdio({ TEST_ADMIN_AUDIT_LOG_CONFIG_JSON: JSON.stringify(value) }, async client => {
            const reply = await call(client, "purview_get_admin_audit_log_config", {});
            assert.equal(reply.isError, true);
            assert.deepEqual(reply.content, [{ type: "text", text: "invalid_response" }]);
            assert.equal(reply.structuredContent, undefined);
        });
    }
});

test("new Admin getters sanitize wrapped HTTP failures", () => {
    const operations = ["list_audit_log_retention_policies", "list_compliance_searches", "list_compliance_search_actions",
        "list_compliance_cases", "list_auto_sensitivity_label_rules", "list_dlp_keyword_dictionaries",
        "list_app_retention_rules", "list_hold_compliance_policies", "list_supervisory_review_policies",
        "list_supervisory_review_rules", "list_file_plan_departments"];
    const notFound = runHost(operations.map((op, index) => request(index + 1, op)), { TEST_STATUS: "admin404" });
    assert.deepEqual(notFound.map(reply => reply.error), operations.map(() => "not_found"));
    for (const [status, code, operation] of [
        ["admin401", "not_connected", "list_compliance_searches"],
        ["admin403", "access_denied", "list_auto_sensitivity_label_rules"],
        ["admin401", "not_connected", "list_app_retention_rules"],
        ["admin403", "access_denied", "list_hold_compliance_policies"],
        ["admin401", "not_connected", "list_supervisory_review_rules"],
        ["admin403", "access_denied", "list_file_plan_departments"],
    ]) {
        const log = marker(`${status}-${operation}`);
        const replies = runHost([request(1, operation), request(2, operation)], { TEST_STATUS: status, TEST_MARKER: log });
        assert.deepEqual(replies.map(reply => reply.error), [code, "not_connected"]);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify", "read", "disconnect"]);
    }
});

test("Exchange Admin getters sanitize wrapped HTTP failures, including the journal transport read", () => {
    const operations = ["list_exchange_retention_policies", "list_exchange_retention_tags", "list_journal_rules",
        "list_management_roles"];
    for (const [operation, data] of [...operations.map(op => [op, ""]), ["list_journal_rules", "transport-config"]]) {
        for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
            const replies = runHost([request(1, operation), request(2, operation)], {
                TEST_STATUS: `admin${status}`, TEST_DATA: data,
            });
            assert.deepEqual(replies.map(reply => reply.error), [code, status === "404" ? code : "not_connected"],
                `${operation} ${data} HTTP ${status}`);
        }
    }
});

test("Admin getters map wrapped HTTP errors and preserve the session only after 404", () => {
    const operations = ["list_transport_rules", "get_organization_config", "list_accepted_domains",
        "list_remote_domains", "list_inbound_connectors", "list_outbound_connectors", "list_device_tenant_policies",
        "list_device_configuration_policies", "list_dlp_sit_rule_packages", "list_management_role_assignments",
        "list_role_assignment_policies", "list_case_hold_rules"];
    for (const operation of operations) {
        const [, , args] = cases.find(([, name]) => name === operation);
        for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["404", "not_found"]]) {
            const label = `${operation} HTTP ${status}`;
            const log = marker(`${operation}-admin${status}`);
            const [first, second] = runHost([request(1, operation, args), request(2, operation, args)], {
                TEST_STATUS: `admin${status}`, TEST_STATUS_ONCE: "1", TEST_MARKER: log,
            });
            assert.deepEqual(first, { id: "1", ok: false, error: code }, label);
            if (status === "404") {
                assert.equal(second.ok, true, label);
            } else {
                assert.deepEqual(second, { id: "2", ok: false, error: "not_connected" }, label);
            }
            assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/),
                ["connect", "verify", "read", status === "404" ? "read" : "disconnect"], label);
        }
    }
});

test("bridge projections normalize integral counts and zone-less dates", () => {
    const result = spawnSync(pwsh, ["-NoProfile", "-NonInteractive", "-Command", `
        $ErrorActionPreference = 'Stop'
        . (Join-Path $env:TEST_BRIDGE_DIRECTORY Operations.ps1)
        . (Join-Path $env:TEST_BRIDGE_DIRECTORY Connection.ps1)
        $failure = [System.Net.Http.HttpRequestException]::new('synthetic', $null, [System.Net.HttpStatusCode]::NotFound)
        $failure.Data['StatusCode'] = 403
        ConvertTo-Json -Compress -InputObject @{
            counts = @(
                (Limit-Count ([double]2.0))
                (Limit-Count ([decimal]2))
                (Limit-Count ([uint32]2))
                (Limit-Count ([double]2.5))
                (Limit-Count ([double]-1.0))
                (Limit-Count ([double]::NaN))
                (Limit-Count ([double]::PositiveInfinity))
                (Limit-Count $true)
                (Limit-Count @(2))
                (Limit-Count '9007199254740991')
                (Limit-Count '9007199254740992')
            )
            date = Limit-Date ([datetime]::new(2026, 4, 1, 12, 0, 0, [DateTimeKind]::Unspecified))
            error = Get-UpstreamErrorCode @{ Exception = $failure }
        }
    `], {
        encoding: "utf8", timeout: 15_000,
        env: { ...process.env, TZ: "America/Los_Angeles", TEST_BRIDGE_DIRECTORY: join(staged, "bridge") },
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stderr, "");
    assert.deepEqual(JSON.parse(result.stdout), {
        counts: [2, 2, 2, null, null, null, null, null, null, 9007199254740991, null],
        date: "2026-04-01T12:00:00.0000000Z",
        error: "access_denied",
    });
});

test("compliance posture validates JSON arrays from the real premium regulation getter", () => {
    const first = { id: "1" };
    const second = { id: "2" };
    for (const [payload, count] of [
        [[first, second], 2],
        [[first, null, second], 2],
        [[[first, second]], null],
        [["text", 42, false], null],
        [[first, 42], null],
        [[first, [second]], null],
        [[first], 1],
        [first, null],
        [{ value: [first, second] }, 2],
        [{ title: "Regulation" }, 1],
    ]) {
        const json = JSON.stringify(payload);
        const [reply] = runHost([request(1, "get_compliance_posture", {})], { TEST_PREMIUM_RESPONSE_JSON: json });
        assert.equal(reply.ok, true, json);
        assert.equal(reply.data.premiumRegulationCount, count, json);
    }
});

const wave16Lists = ["list_compliance_manager_regulation_templates", "list_dlp_edm_schemas", "list_ediscovery_role_mappings"];
const wave16Status = ["get_insider_risk_tenant_status", "get_communication_compliance_service_settings"];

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

test("shared output text caps strings at 500 UTF-16 code units", () => {
    const boundary = "😀".repeat(250);
    const schema = outputs.list_transport_rules;
    const payload = description => ({
        items: [{ id: "rule", name: null, state: null, mode: null, priority: null, description }],
        limitReached: false,
    });
    assert.equal(schema.safeParse(payload(boundary)).success, true);
    assert.equal(schema.safeParse(payload(boundary + "x")).success, false);
});

test("filters precede slicing and full pages, short pages and empty arrays retain their meaning", async () => {
    await withStdio({}, async client => {
        const second = await call(client, name, { page: 2, pageSize: 1 });
        assert.equal(second.structuredContent.items[0].id, "second");
        const empty = await call(client, name, { page: 10, pageSize: 1 });
        assert.deepEqual(empty.structuredContent, { items: [], limitReached: false });
        const short = await call(client, name, { page: 1, pageSize: 3 });
        assert.equal(short.structuredContent.limitReached, false);
        const activity = await call(client, "purview_search_activity_explorer", { days: 7, pageSize: 3 });
        assert.equal(activity.structuredContent.limitReached, true);
        const filter = await call(client, "purview_list_alert_policies", { ...page, enabledOnly: false, severity: "High" });
        assert.equal(filter.structuredContent.items[0].enabled, false);
    });
});

test("MCP rejects malformed bridge projections and hides unknown errors", async () => {
    const results = [null, [{ id: "id", name: "label", priority: 0, Raw: "fake-secret" }],
        [{ id: "id", name: "x".repeat(501), priority: 1 }], Array(2).fill({ id: "id", name: "label", priority: 1 }),
        new BridgeError("fake-secret")];
    const server = createServer({ invoke: async () => {
        const result = results.shift();
        if (result instanceof Error) throw result;
        return result;
    } });
    const client = new Client({ name: "invalid-projection", version: "1" });
    const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
    try {
        await server.connect(serverTransport);
        await client.connect(clientTransport);
        for (const code of ["invalid_response", "invalid_response", "invalid_response", "invalid_response", "operation_failed"]) {
            const reply = await call(client, name, page);
            assert.ok(reply.isError);
            assert.equal(reply.content[0].text, code);
        }
    } finally {
        await client.close();
        await server.close();
    }
});

test("PowerShell caps serialized pages and can continue after a rejected projection", () => {
    const [oversized, small] = runHost([
        request(1, "list_dlp_policies", { page: 1, pageSize: 50 }),
        request(2, "get_audit_status", {}),
    ], { TEST_DATA: "host-overflow" });
    assert.equal(oversized.error, "invalid_response");
    assert.deepEqual(small.data, { enabled: false });
    assert.equal(runHost([request(1)], { TEST_DATA: "malformed" })[0].error, "invalid_response");
});

test("stdio caps the complete frame including both projections", async () => {
    await withStdio({ TEST_DATA: "frame-overflow" }, async client => {
        const oversized = await call(client, "purview_list_dlp_policies", { page: 1, pageSize: 50 });
        assert.equal(oversized.content[0].text, "invalid_response");
        const small = await call(client, "purview_list_dlp_policies", page);
        assert.ok(!small.isError);
    });
});

test("401, 403 and wrapped transport denials disconnect and latch the session", () => {
    for (const [status, code] of [["401", "not_connected"], ["403", "access_denied"], ["wrapped403", "access_denied"]]) {
        const log = marker("denial-" + status);
        const result = runHost([request(1), request(2)], { TEST_STATUS: status, TEST_MARKER: log });
        assert.deepEqual(result.map(reply => reply.error), [code, "not_connected"]);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify", "read", "disconnect"]);
    }
});

test("404 and authorization-like text preserve the verified session", () => {
    for (const [status, code] of [["404", "not_found"], ["text", "upstream_failed"]]) {
        const log = marker("non-denial-" + status);
        assert.deepEqual(runHost([request(1), request(2)], { TEST_STATUS: status, TEST_MARKER: log }).map(reply => reply.error),
            [code, code]);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify", "read", "read"]);
    }
});

test("operator and tenant mismatches and unverified identity block reads", () => {
    for (const change of ["operator", "tenant", "unverified-account", "unverified-tenant"]) {
        const log = marker(change);
        const replies = runHost([request(1), request(2)], { TEST_CHANGE: change, TEST_MARKER: log });
        assert.deepEqual(replies.map(reply => reply.error), ["not_connected", "not_connected"]);
        assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify", "disconnect"]);
    }
});

test("session changes during a read discard its result and latch the session", () => {
    const log = marker("changed-during-read");
    const result = runHost([request(1), request(2)], { TEST_CHANGE: "during-read", TEST_MARKER: log });
    assert.deepEqual(result.map(reply => reply.error), ["not_connected", "not_connected"]);
    assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), ["connect", "verify", "read", "disconnect"]);
});

for (const change of ["refresh", "refresh-fails", "cookie"]) {
    test(`session verification after ${change}`, { timeout: 15_000 }, async () => {
        const log = marker(change);
        const trigger = marker(change + "-trigger");
        const child = spawn(pwsh, pwshArgs, {
            env: { ...env, TEST_CHANGE: change, TEST_MARKER: log, TEST_CHANGE_FILE: trigger },
        });
        const closed = once(child, "close");
        child.stderr.resume();
        const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
        const send = async id => {
            child.stdin.write(JSON.stringify(request(id)) + "\n");
            return JSON.parse((await lines.next()).value);
        };
        try {
            assert.ok((await send(1)).ok);
            writeFileSync(trigger, "");
            const second = await send(2);
            if (change === "refresh-fails") {
                assert.equal(second.error, "not_connected");
                assert.equal((await send(3)).error, "not_connected");
            } else assert.ok(second.ok);
            const expected = ["connect", "verify", "read"];
            if (change !== "cookie") expected.push("refresh");
            expected.push(...(change === "refresh-fails" ? ["disconnect"] : ["verify", "read"]));
            assert.deepEqual(readFileSync(log, "utf8").trim().split(/\r?\n/), expected);
        } finally {
            child.stdin.end();
            child.kill();
            await closed;
        }
    });
}

test("software passkey is opt-in and invalid configuration stays sanitized", () => {
    assert.equal(runHost([request(1)], { PURVIEW_MCP_AUTH: "" })[0].error, "not_connected");
    for (const overrides of [
        { PURVIEW_MCP_AUTH: "invalid" }, { PURVIEW_MCP_TENANT_ID: operator.PURVIEW_MCP_TENANT_ID + "\n" },
        { PURVIEW_MCP_OPERATOR: "operator @example.test" },
        { PURVIEW_MCP_AUTH: "software-passkey", PURVIEW_MCP_PASSKEY_FILE: "relative.passkey" },
        { PURVIEW_MCP_AUTH: "software-passkey", PURVIEW_MCP_PASSKEY_FILE: root },
    ]) assert.equal(runHost([request(1)], overrides)[0].error, "invalid_configuration");
    assert.ok(runHost([request(1)], { PURVIEW_MCP_AUTH: "software-passkey", PURVIEW_MCP_PASSKEY_FILE: key })[0].ok);
});

test("SSO requires a valid operator configuration and verifies identity before reading", () => {
    const sso = { PURVIEW_MCP_AUTH: "sso" };
    const success = marker("sso-success");
    assert.ok(runHost([request(1)], { ...sso, TEST_MARKER: success })[0].ok);
    assert.deepEqual(readFileSync(success, "utf8").trim().split(/\r?\n/), ["connect", "verify", "read"]);

    const invalid = marker("sso-invalid");
    for (const overrides of [
        { PURVIEW_MCP_TENANT_ID: "" },
        { PURVIEW_MCP_TENANT_ID: operator.PURVIEW_MCP_TENANT_ID + "\n" },
        { PURVIEW_MCP_OPERATOR: "" },
        { PURVIEW_MCP_OPERATOR: "operator @example.test" },
    ]) {
        assert.equal(runHost([request(1)], { ...sso, ...overrides, TEST_MARKER: invalid })[0].error, "invalid_configuration");
        assert.equal(existsSync(invalid), false);
    }

    const mismatch = marker("sso-operator-mismatch");
    assert.equal(runHost([request(1)], { ...sso, TEST_CHANGE: "operator", TEST_MARKER: mismatch })[0].error, "not_connected");
    assert.deepEqual(readFileSync(mismatch, "utf8").trim().split(/\r?\n/), ["connect", "verify", "disconnect"]);
});

test("software passkey rejects group and other permissions", { skip: process.platform === "win32" }, () => {
    const path = join(root, "public.passkey");
    writeFileSync(path, "synthetic");
    for (const mode of [0o640, 0o604]) {
        chmodSync(path, mode);
        const log = marker(String(mode));
        const replies = runHost([request(1)], { PURVIEW_MCP_AUTH: "software-passkey", PURVIEW_MCP_PASSKEY_FILE: path, TEST_MARKER: log });
        assert.equal(replies[0].error, "invalid_configuration");
        assert.equal(existsSync(log), false);
    }
});

test("stdio sanitizes JSON-RPC faults and even bounds error frames with oversized identifiers", { timeout: 15_000 }, async () => {
    const child = spawn(process.execPath, [join(staged, "dist/index.js")], {
        env: { ...env, PURVIEW_MCP_AUTH: "" },
    });
    const closed = once(child, "close");
    child.stderr.resume();
    const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
    const send = message => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
    try {
        send({ id: 1, method: "private-argument", params: {} });
        const fault = JSON.parse((await lines.next()).value);
        assert.deepEqual(fault.error, { code: -32601, message: "invalid_request" });

        // Escaped output must fit the limit even when the input frame fits the SDK buffer.
        const id = "a".repeat(32000);
        send({ id, method: "tools/call", params: { name, arguments: { page: 1, pageSize: 0 } } });
        const invalid = (await lines.next()).value;
        assert.ok(Buffer.byteLength(invalid) + 1 <= 256 * 1024);
        assert.equal(JSON.parse(invalid).result.content[0].text, "invalid_arguments");
    } finally {
        child.stdin.end();
        await closed;
    }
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

function wireResponses(operation, route, inputs) {
    const args = operation.startsWith("get_") ? {} : page;
    return runHost(inputs.map((_, i) => request(i + 1, operation, args)), {
        TEST_WIRE_ROUTE: route, TEST_WIRE_JSON: JSON.stringify(inputs),
    });
}

function rejectWireResponses(operation, route, inputs) {
    const replies = wireResponses(operation, route, inputs);
    replies.forEach((reply, i) => assert.deepEqual(reply, { id: String(i + 1), ok: false, error: "invalid_response" },
        `${route} ${JSON.stringify(inputs[i])}`));
}

const malformed = [[], 1, false, "text", null, {}];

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

const invalidFlags = [[], [true], "[true]", "[1]", "true", "false", 0, 1, {}, null];
const invalidCounts = [[], [1], "[1]", "1", true, false, {}, -1, 1.5, Number.MAX_SAFE_INTEGER + 1, null];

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

const roleRow = { DisplayName: "Pilot", RoleIdentifier: { RoleId: "r1" }, IsEnabled: true, IsBuiltIn: false };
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
