// Run every client against the same clean production install, each in a fresh process.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";
import { cpSync, mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
import { operator, stageFixture, cases } from "./fixture.mjs";

const scratch = mkdtempSync(join(realpathSync(tmpdir()), "purview-installed-"));
const checkout = join(scratch, "checkout");
const cwd = join(checkout, "mcp");
const npm = (...args) => execFileSync(process.execPath, [process.env.npm_execpath, ...args], { cwd, stdio: "inherit" });

const smokeEnv = {
    PATH: process.env.PATH, HOME: process.env.HOME, TMPDIR: scratch,
    PURVIEW_MCP_PWSH: process.env.PURVIEW_MCP_PWSH ?? "",
    ...operator,
};

async function smoke(root, synthetic) {
    const child = spawn(process.execPath, [join(root, "mcp/dist/index.js")], {
        cwd: scratch, timeout: 30000,
        env: { ...smokeEnv, PURVIEW_MCP_AUTH: synthetic ? "browser" : "" },
    });
    const closed = once(child, "close");
    let diagnostics = "";
    child.stderr.on("data", chunk => { diagnostics += chunk; });
    const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
    let id = 0;
    const send = message => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
    async function call(method, params) {
        send({ id: ++id, method, params });
        const { value } = await lines.next();
        assert.ok(value, `No ${method} response from ${root}`);
        assert.ok(Buffer.byteLength(value) + 1 <= 256 * 1024);
        assert.doesNotMatch(value, /secret-cookie|fake-secret|private-argument/);
        const reply = JSON.parse(value);
        assert.equal(reply.jsonrpc, "2.0");
        assert.equal(reply.id, id);
        assert.ok(reply.result);
        return reply.result;
    }
    const tool = (name, args) => call("tools/call", { name, arguments: args });
    try {
        await call("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "smoke", version: "1" } });
        send({ method: "notifications/initialized" });
        const { tools } = await call("tools/list", {});
        assert.equal(tools.length, 100);
        assert.deepEqual(tools.map(t => t.name).sort(), cases.map(([name]) => name).sort());
        assert.ok(tools.every(t => t.annotations.readOnlyHint && t.annotations.openWorldHint &&
            t.inputSchema.additionalProperties === false && t.outputSchema.properties.items));
        const [name, , args] = cases[0];
        const invalid = await tool(name, { ...args, "private-argument": "secret" });
        assert.ok(invalid.isError);
        assert.equal(invalid.content[0].text, "invalid_arguments");
        if (synthetic) {
            for (const [toolName, operation, input] of cases) {
                const result = await tool(toolName, input);
                assert.ok(!result.isError, toolName);
                assert.deepEqual(JSON.parse(result.content[0].text), result.structuredContent);
                const { items, limitReached } = result.structuredContent;
                if (input.pageSize) {
                    assert.ok(Array.isArray(items) && items.length > 0 && items.length <= input.pageSize);
                    assert.equal(limitReached, items.length === input.pageSize);
                    if (operation === "list_compliance_manager_assessments") assert.equal(items[0].name, "Pilot");
                    if (operation === "list_compliance_manager_improvement_actions") assert.equal(items[0].id, "action-1");
                    if (operation === "list_management_role_assignments") assert.equal(items[0].role, "Audit");
                    if (operation === "list_role_assignment_policies") assert.equal(items[0].assignedRoleCount, 2);
                    if (operation === "list_case_hold_rules") assert.equal(items[0].policy, "policy-id");
                    if (operation === "list_transport_rules") assert.equal(items[0].id, "transport-rule");
                    if (operation === "list_accepted_domains") assert.equal(items[0].domainName, "example.test");
                    if (operation === "list_insider_risk_policy_scoring_defaults") assert.deepEqual(items[0], {
                        scenario: "DepartingEmployeeSPV", triggerGroupingCategoryCount: 2, indicatorGroupingCategoryCount: 4,
                        extensibleIndicatorGroupingCategoryCount: 1, extensibleTriggerGroupingCategoryCount: 0,
                    });
                    if (operation === "list_inbound_connectors") assert.deepEqual(items[0], {
                        id: "in", name: "Inbound", connectorType: "Partner", enabled: false, requireTls: true, comment: "x".repeat(499),
                    });
                    if (operation === "list_outbound_connectors") assert.deepEqual(items[0], {
                        id: "out", name: "Outbound", connectorType: null, enabled: null,
                        tlsSettings: "DomainValidation", useMxRecord: false, comment: null,
                    });
                    if (operation === "list_remote_domains") assert.equal(items[0].autoForwardEnabled, false);
                    if (operation === "list_device_tenant_policies") assert.equal(items[0].enabled, false);
                    if (operation === "list_device_configuration_policies") assert.deepEqual(items[0], {
                        id: "config-2", name: "Pilot", mode: "Enable", enabled: false,
                    });
                    if (operation === "list_ediscovery_case_admins") assert.deepEqual(items[0], {
                        id: "a1", roleName: "Case Admin", type: "User",
                    });
                    if (operation === "list_role_definitions") assert.deepEqual(items[0], {
                        id: "r1", name: "Case Management", roleType: "RBACRole", isEnabled: true, isBuiltIn: true, isCustom: false,
                    });
                    if (operation === "list_file_plan_authorities") assert.deepEqual(items[0], {
                        id: "a1", name: "Regulator", readOnly: false, propertyType: "Authority",
                    });
                    if (operation === "list_file_plan_categories") assert.deepEqual(items[0], {
                        id: "c1", name: "Contracts", readOnly: true, propertyType: "Category",
                    });
                    if (operation === "list_file_plan_citations") assert.deepEqual(items[0], {
                        id: "law1", name: "Statute", readOnly: false, propertyType: "Citation", jurisdiction: "US",
                    });
                    if (operation === "list_file_plan_reference_ids") assert.deepEqual(items[0], {
                        id: "ref1", name: "Record", readOnly: true, propertyType: "ReferenceId",
                    });
                    if (operation === "list_file_plan_subcategories") assert.deepEqual(items[0], {
                        id: "sc1", name: "Invoices", readOnly: false, propertyType: "SubCategory",
                    });
                    if (operation === "list_communication_compliance_notice_templates") assert.deepEqual(items[0], {
                        id: "notice", name: "Escalation", createdDateTime: "2026-05-30T07:27:08.0000000+00:00",
                        lastModifiedDateTime: "2026-06-01T00:00:00.0000000+00:00",
                    });
                    if (operation === "list_protection_compliance_policies") assert.deepEqual(items[0], {
                        id: "p1", name: "Protection", mode: "Enforce", enabled: false,
                    });
                    if (operation === "list_insider_risk_tags") assert.deepEqual(items[0], {
                        id: "t1", name: "Review", tagType: "Custom", category: "Case",
                    });
                    if (operation === "list_data_connectors") assert.deepEqual(items[0], {
                        id: "chat", name: "Chat", category: "Messages", publisher: "Example", isBuiltIn: true, isInPreview: false,
                    });
                    if (operation === "list_subscribed_skus") assert.deepEqual(items[0], {
                        id: "s1", skuId: "sku", skuPartNumber: "P1", capabilityStatus: "Enabled",
                        consumedUnits: 0, prepaidEnabledUnits: 15, appliesTo: "User",
                    });
                    if (operation === "list_directory_roles") assert.deepEqual(items[0], {
                        id: "d1", name: "Reader", roleTemplateId: "template",
                    });
                    if (operation === "list_service_announcement_messages") assert.deepEqual(items[0], {
                        id: "m1", title: "Update", category: "planForChange", severity: "normal", isMajorChange: false,
                        startDateTime: "2026-01-01T11:00:00.0000000+00:00", lastModifiedDateTime: "2026-01-02T00:00:00.0000000+00:00",
                    });
                    if (operation === "list_conditional_access_policies") assert.deepEqual(items[0], {
                        id: "p1", name: "Require MFA", state: "enabled", createdDateTime: "2026-01-01T11:00:00.0000000+00:00",
                        modifiedDateTime: "2026-01-02T00:00:00.0000000+00:00",
                    });
                    if (operation === "list_mcas_app_connectors") assert.deepEqual(items[0], {
                        id: "c1", name: "Cloud", status: "Connected", appId: 42,
                    });
                    if (operation === "list_administrative_units") assert.deepEqual(items[0], {
                        id: "au-1", name: "East", membershipType: "Assigned", visibility: "Public", isMemberManagementRestricted: false,
                    });
                    if (operation === "list_communication_compliance_settings") assert.deepEqual(items[0], {
                        settingType: "Privacy", id: "privacy", createdDateTime: "2026-01-01T11:00:00.0000000+00:00",
                        lastModifiedDateTime: "2026-01-02T00:00:00.0000000+00:00",
                    });
                    if (operation === "list_dlp_sit_rule_packages") assert.deepEqual(items[0], {
                        id: null, name: "Microsoft Rule Package", isDefault: true, version: null,
                        publisher: "Microsoft Corporation", rulePackId: null,
                    });
                    if (operation === "list_entra_roles") assert.equal(items[0].isAssigned, true);
                } else {
                    assert.ok(items && !Array.isArray(items));
                    if (operation === "get_transport_journaling_config") assert.deepEqual(items, {
                        voicemailJournalingEnabled: false, journalingReportNdrToConfigured: true,
                    });
                    if (operation === "get_insider_risk_activity_aggregates") assert.deepEqual(items, { aggregateCount: 2 });
                    if (operation === "get_insider_risk_agent_risk_aggregates") assert.deepEqual(items, { aggregateCount: 1 });
                    if (operation === "get_insider_risk_indicator_limits") assert.deepEqual(items, {
                        variantOverallLimit: 100, variantPerIndicatorLimit: null,
                    });
                    if (operation === "get_admin_audit_log_config") assert.deepEqual(items, {
                        unifiedAuditLogIngestionEnabled: true, adminAuditLogEnabled: false,
                        adminAuditLogAgeLimit: "90.00:00:00", logLevel: "None",
                    });
                    if (operation === "get_insider_risk_onboarding_checklist") assert.deepEqual(items, {
                        id: "checklist", version: 2, assignRolesToTeamStatus: "Complete", reviewUsersStatus: "Pending", completed: false,
                    });
                    if (operation === "get_data_security_overview") assert.deepEqual(items, {
                        cloudCount: 2, totalNotProtectedItemCount: 42, fullyScannedWorkloadCount: 0, sensitiveInformationTypeWorkloadCount: 1,
                    });
                    if (operation === "get_information_barrier_analytics_settings") assert.deepEqual(items, {
                        riskSpotlightingAnalyticsEnabled: false, description: "Information Barriers risk spotlighting analytics is disabled.",
                    });
                    if (operation === "get_compliance_manager_tenant_filters") assert.deepEqual(items, {
                        filterCategoryCount: 2, categories: [{ name: "service", valueCount: 1 }, { name: null, valueCount: 2 }],
                    });
                    if (operation === "get_insider_risk_settings") assert.deepEqual(items, {
                        policyCount: 1, customIndicatorCount: 1, isComplianceOnboarded: true, isMdatpOnboarded: false,
                        isMcasEnabled: false, isComplianceAlertsSharing: true, supportedMachineCount: 14,
                    });
                    if (operation === "get_audit_overview") assert.deepEqual(items, {
                        auditEnabled: false, unifiedAuditLogEnabled: true, searchTotalCount: 2, searchHasMorePages: true,
                    });
                    if (operation === "get_communication_compliance_overview") assert.deepEqual(items, {
                        isMaintenanceMode: false, shouldRedirectToCcs: true, policyCount: 2, systemPolicyCount: 1,
                        customPolicyCount: 1, noticeTemplateCount: 2, settingCount: 3,
                    });
                    if (operation === "get_ocr_settings") assert.deepEqual(items, {
                        mode: "Enable", isEnabled: true, isUsageBlocked: false,
                        estimationState: "NotStarted", distributionStatus: "Pending", distributionSyncStatus: null,
                    });
                    if (operation === "get_dlp_settings") assert.deepEqual(items, {
                        applicationGroupCount: 0, printerGroupCount: 1, fileExtensionGroupCount: 0, removableMediaGroupCount: 0,
                        advancedClassificationEnabled: true, auditFileActivityEnabled: false,
                        bandwidthLimitEnabled: null, dailyBandwidthLimitInMb: 42,
                    });
                    if (operation === "get_device_health") assert.deepEqual(items, {
                        updatedLast1DayCount: 0, last1DayCount: 1, last3DayCount: 3, last7DayCount: 7, last30DayCount: 30,
                    });
                    if (operation === "get_records_management_settings") assert.deepEqual(items, {
                        enableRecordVersioning: true, allowDeletionOnSharePoint: false,
                        allowDeletionOnOneDrive: true, allowEditingRecordProperties: false,
                    });
                    if (operation === "get_dlp_alert_insights") assert.deepEqual(items, {
                        startTime: "2026-05-23T00:00:00.0000000+00:00", endTime: "2026-05-30T00:00:00.0000000+00:00",
                        policyCount: 1, ruleCount: 2, totalAlertsGenerated: 3,
                    });
                    if (operation === "get_data_connector_status") assert.deepEqual(items, {
                        hasValidLicense: true, canUseConnectorService: true, hasStorageAccount: false, isReady: false, inUseJobCount: 1,
                    });
                    if (operation === "get_organization_config") assert.deepEqual(items, {
                        name: "Example", displayName: "Example Organization", auditDisabled: false,
                        oauth2ClientProfileEnabled: true, mailTipsAllTipsEnabled: true, defaultPublicFolderAgeLimit: "30.00:00:00",
                    });
                    if (operation === "get_insider_risk_tenant_status") assert.deepEqual(items, {
                        isComplianceOnboarded: true, isMdatpOnboarded: false, complianceAlertsSharing: true,
                        supportedMachinesCount: 14, totalMachinesCount: 125,
                    });
                    if (operation === "get_communication_compliance_service_settings") assert.deepEqual(items, {
                        id: "service-settings", isMaintenanceMode: false, shouldRedirectToCcs: true,
                    });
                    if (operation === "get_tenant_context") assert.deepEqual(items, {
                        environmentName: "Production", orgId: operator.PURVIEW_MCP_TENANT_ID, geoRegion: "NAM", dataCenter: "dc",
                    });
                }
            }
        } else {
            for (const [toolName, , input] of cases) {
                const result = await tool(toolName, input);
                assert.ok(result.isError, toolName);
                assert.equal(result.content[0].text, "not_connected", toolName);
            }
        }
    } finally {
        child.stdin.end();
        assert.deepEqual(await closed, [0, null]);
        assert.ok((await lines.next()).done);
        assert.equal(diagnostics, "");
    }
}

function checkImportOnly() {
    const entry = pathToFileURL(join(cwd, "dist/index.js")).href;
    const script = `
        import assert from "node:assert/strict";
        const signals = ["SIGINT", "SIGTERM"];
        const stdinEvents = ["data", "end", "error"];
        const listeners = () => [
            ...signals.map(event => process.listenerCount(event)),
            ...stdinEvents.map(event => process.stdin.listenerCount(event)),
        ];
        const before = listeners();
        const { createServer } = await import(${JSON.stringify(entry)});
        assert.equal(typeof createServer, "function");
        assert.deepEqual(listeners(), before);
    `;
    for (const args of [[], [join(cwd, "package.json")], [join(scratch, "missing.js")]]) {
        const output = execFileSync(process.execPath, ["--input-type=module", "--eval", script, ...args], {
            cwd: scratch, timeout: 10000, encoding: "utf8",
        });
        assert.equal(output, "");
    }
}

async function checkAlias() {
    const alias = join(scratch, "checkout-alias");
    try {
        symlinkSync(checkout, alias, process.platform === "win32" ? "junction" : "dir");
    } catch (error) {
        if (!["EACCES", "EPERM", "ENOSYS", "ENOTSUP"].includes(error.code)) throw error;
        console.log(`Installed alias check skipped: ${error.code}`);
        return;
    }
    await smoke(alias, false);
    console.log("Installed stdio passed through a directory alias.");
}

try {
    mkdirSync(cwd, { recursive: true });
    for (const file of ["package.json", "package-lock.json"]) {
        cpSync(new URL("../" + file, import.meta.url), join(cwd, file));
    }
    stageFixture(checkout);
    if (process.argv.includes("--prebuilt")) {
        // CI has just compiled and tested this exact artifact.
        cpSync(new URL("../dist", import.meta.url), join(cwd, "dist"), { recursive: true });
    } else {
        for (const file of ["src", "tsconfig.json"]) {
            cpSync(new URL("../" + file, import.meta.url), join(cwd, file), { recursive: true });
        }
        npm("ci", "--ignore-scripts", "--no-audit");
        npm("run", "build");
    }
    npm("ci", "--omit=dev", "--ignore-scripts", "--no-audit");
    await smoke(checkout, false);
    console.log("Installed stdio passed through the canonical path.");
    checkImportOnly();
    console.log("Installed import added no stdio or shutdown listeners.");
    await checkAlias();
    await smoke(checkout, true);
    mkdirSync(join(cwd, "tests"));
    for (const file of ["live-read.mjs", "fixture.mjs"]) {
        cpSync(new URL(file, import.meta.url), join(cwd, "tests", file));
    }
    const report = execFileSync(process.execPath, [join(cwd, "tests/live-read.mjs")], {
        cwd: scratch, encoding: "utf8", timeout: 120000,
        env: { ...smokeEnv, PURVIEW_MCP_AUTH: "sso" },
    });
    assert.deepEqual(report.trim().split(/\r?\n/).map(line => line.match(/^(\w+) ok=true count=\d+$/)?.[1]),
        cases.map(([name]) => name));
    console.log("Installed live runner passed with synthetic SSO and no passkey file.");
    console.log(`Installed stdio passed with unsigned-in module and ${cases.length} synthetic operations.`);
} finally {
    rmSync(scratch, { recursive: true, force: true });
}
