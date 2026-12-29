import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { test } from "node:test";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { createServer } from "../dist/index.js";
import { BridgeError, ReadOnlyBridge } from "../dist/bridge.js";
import { outputs } from "../dist/outputs.js";
import { operator, cases } from "./fixture.mjs";
import {
    root, env, name, operation, page, postureSummaries, metadataLists, wave21Lists, wave21Summaries,
    request, pwsh, pwshArgs, marker, runHost, staged, withStdio, call,
} from "./host-fixture.mjs";

const key = join(root, "synthetic.passkey");
writeFileSync(key, "synthetic", { mode: 0o600 });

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
