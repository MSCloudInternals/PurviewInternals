import { statSync } from "node:fs";
import { isAbsolute } from "node:path";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { requestDeadline } from "../dist/bridge.js";
import { outputs } from "../dist/outputs.js";
import { cases } from "./fixture.mjs";

const statuses = new Set([
    "access_denied", "invalid_configuration", "invalid_response", "not_connected",
    "not_found", "operation_failed", "session_lost", "session_timed_out", "upstream_failed",
]);

let client;
let transport;
try {
    const mode = process.env.PURVIEW_MCP_AUTH;
    if (mode === "software-passkey") {
        const path = process.env.PURVIEW_MCP_PASSKEY_FILE;
        if (!path || !isAbsolute(path)) throw new Error("invalid_configuration");
        const file = statSync(path);
        if (!file.isFile() || (process.platform !== "win32" && (file.mode & 0o077) !== 0)) {
            throw new Error("invalid_configuration");
        }
    } else if (mode !== "sso") {
        throw new Error("invalid_configuration");
    }

    transport = new StdioClientTransport({
        command: process.execPath,
        args: [fileURLToPath(new URL("../dist/index.js", import.meta.url))],
        env: process.env,
        stderr: "pipe",
    });
    client = new Client({ name: "purview-live-read-validation", version: "1" });
    await client.connect(transport);
    transport.stderr?.resume();
    const { tools } = await client.listTools();
    if (tools.length !== 100 ||
        JSON.stringify(tools.map(tool => tool.name).sort()) !== JSON.stringify(cases.map(([name]) => name).sort())) {
        throw new Error("invalid_response");
    }

    for (const [index, [name, operation]] of cases.entries()) {
        const input = operation.startsWith("get_") ? {}
            : operation === "search_activity_explorer" ? { days: 7, pageSize: 5 } : { page: 1, pageSize: 5 };
        const reply = await client.callTool({ name, arguments: input }, undefined, { timeout: requestDeadline(operation, index === 0) + (index === 0 ? 30_000 : 10_000) });
        if (reply.isError) {
            const code = reply.content?.[0]?.text;
            console.log(`${name} ok=false status=${statuses.has(code) ? code : "operation_failed"}`);
            process.exitCode = 1;
            if (["access_denied", "not_connected", "invalid_configuration", "session_lost", "session_timed_out"].includes(code)) break;
            continue;
        }
        const { items, limitReached } = reply.structuredContent ?? {};
        const valid = outputs[operation].safeParse(reply.structuredContent).success &&
            (!input.pageSize || (items.length <= input.pageSize && (items.length < input.pageSize || limitReached)));
        if (!valid) {
            console.log(`${name} ok=false status=invalid_response`);
            process.exitCode = 1;
            continue;
        }
        console.log(`${name} ok=true count=${Array.isArray(items) ? items.length : 1}`);
    }
} catch (error) {
    console.error(`live ok=false status=${statuses.has(error?.message) ? error.message : "operation_failed"}`);
    process.exitCode = 1;
} finally {
    try { await client?.close(); } catch { process.exitCode = 1; }
    try { await transport?.close(); } catch { process.exitCode = 1; }
}
