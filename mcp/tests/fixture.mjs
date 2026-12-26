import { cpSync, mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export const operator = {
    PURVIEW_MCP_TENANT_ID: "11111111-1111-1111-1111-111111111111",
    PURVIEW_MCP_OPERATOR: "operator@example.test",
};

export function stageFixture(root) {
    const module = join(root, "PurviewInternals");
    mkdirSync(module, { recursive: true });
    cpSync(new URL("./fixtures/FakePurview.psm1", import.meta.url), join(module, "FakePurview.psm1"));
    for (const getter of ["Get-PurviewAuditOverview", "Get-PurviewAdminAuditLogConfig", "Get-PurviewAuditStatus",
        "Get-PurviewAuditSearchResult", "Get-PurviewCommunicationComplianceOverview", "Get-PurviewCommunicationCompliancePolicy",
        "Get-PurviewCommunicationComplianceNoticeTemplate", "Test-PurviewCommunicationComplianceCapability",
        "Get-PurviewOcrSetting", "Get-PurviewDataConnector", "Get-PurviewAdministrativeUnit",
        "Get-PurviewDeviceConfigurationPolicy", "Get-PurviewDlpSetting",
        "Get-PurviewRecordsManagementSetting", "Get-PurviewDlpAlertInsight", "Get-PurviewDataConnectorStatus",
        "Get-PurviewCommunicationComplianceSetting", "Get-PurviewInformationBarrierAnalyticsSetting",
        "Get-PurviewComplianceManagerTenantFilter", "Get-PurviewDlpSensitiveInformationTypeRulePackage",
        "Get-PurviewInsiderRiskSetting", "Get-PurviewInsiderRiskCloudAppStatus", "Get-PurviewInsiderRiskIndicatorLimit",
        "Get-PurviewInsiderRiskCustomIndicator", "Get-PurviewInsiderRiskPolicy",
        "Get-PurviewDataSecurityOverview", "Get-PurviewInsiderRiskPolicyScoringDefault",
        "Get-PurviewInsiderRiskTenantStatus", "Get-PurviewCommunicationComplianceServiceSetting",
        "Get-PurviewEDiscoveryRoleMapping", "Get-PurviewComplianceManagerPremiumRegulationSummary"]) {
        cpSync(new URL(`../../PurviewInternals/functions/${getter}.ps1`, import.meta.url), join(module, `${getter}.ps1`));
    }
    for (const helper of ["DomainRecords", "PortalTransport", "ComplianceAdmin", "EndpointDlp",
        "Invoke-PurviewPortalRequest", "Invoke-PurviewProxyRequest"]) {
        cpSync(new URL(`../../PurviewInternals/internal/functions/${helper}.ps1`, import.meta.url), join(module, `${helper}.ps1`));
    }
    writeFileSync(join(module, "PurviewInternals.psd1"), "@{RootModule='FakePurview.psm1';ModuleVersion='1.0.0'}");
    cpSync(new URL("../bridge", import.meta.url), join(root, "mcp/bridge"), { recursive: true });
}

const page = { page: 1, pageSize: 1 };
export const cases = [
    ["list_sensitivity_labels", page],
    ["list_sensitivity_label_policies", page],
    ["list_auto_sensitivity_label_policies", page],
    ["list_auto_sensitivity_label_rules", { ...page, policy: "policy-id" }],
    ["list_retention_labels", page],
    ["list_retention_policies", page],
    ["list_exchange_retention_policies", page],
    ["list_exchange_retention_tags", page],
    ["list_journal_rules", page],
    ["list_management_roles", { ...page, roleType: "Audit" }],
    ["list_retention_label_policies", page],
    ["list_retention_rules", { ...page, policy: "policy-id" }],
    ["list_app_retention_policies", page],
    ["list_app_retention_rules", { ...page, policy: "policy-id" }],
    ["list_hold_compliance_policies", page],
    ["list_supervisory_review_policies", page],
    ["list_supervisory_review_rules", { ...page, policy: "policy-id" }],
    ["list_retention_events", page],
    ["list_file_plan_departments", page],
    ["list_entra_roles", { ...page, assignedOnly: true }],
    ["list_role_groups", page],
    ["list_dlp_keyword_dictionaries", page],
    ["list_dlp_policies", page],
    ["list_dlp_rules", { ...page, policy: "policy-id" }],
    ["list_sensitive_information_types", { ...page, nameContains: "[literal]" }],
    ["list_alert_policies", { ...page, severity: "High", enabledOnly: true }],
    ["list_adaptive_scopes", page],
    ["list_insider_risk_policies", page],
    ["list_insider_risk_indicator_profiles", page],
    ["list_information_barrier_policies", page],
    ["list_information_barrier_segments", page],
    ["list_trainable_classifiers", page],
    ["list_communication_compliance_policies", page],
    ["list_ediscovery_cases", page],
    ["list_audit_log_retention_policies", page],
    ["list_compliance_searches", { ...page, case: "Requested case" }],
    ["list_compliance_search_actions", { ...page, searchName: "Requested search", action: "Export" }],
    ["list_compliance_cases", { ...page, status: "Active" }],
    ["list_compliance_manager_assessments", { ...page, regulationName: "Standard", groupName: "Research" }],
    ["list_compliance_manager_improvement_actions", { ...page, serviceName: "Exchange", actionStatus: "Open" }],
    ["list_management_role_assignments", { ...page, role: "Audit" }],
    ["list_role_assignment_policies", page],
    ["list_case_hold_rules", { ...page, policy: "policy-id" }],
    ["list_transport_rules", { ...page, state: "Enabled", mode: "Enforce" }],
    ["list_accepted_domains", page],
    ["list_insider_risk_policy_scoring_defaults", page],
    ["get_insider_risk_onboarding_checklist", {}],
    ["get_data_security_overview", {}],
    ["list_inbound_connectors", page],
    ["list_outbound_connectors", page],
    ["list_remote_domains", page],
    ["list_device_tenant_policies", page],
    ["list_device_configuration_policies", { ...page, identity: "config-2", name: "Pilot" }],
    ["list_communication_compliance_settings", page],
    ["list_dlp_sit_rule_packages", page],
    ["get_information_barrier_analytics_settings", {}],
    ["get_compliance_manager_tenant_filters", {}],
    ["get_insider_risk_settings", {}],
    ["get_audit_overview", {}],
    ["get_communication_compliance_overview", {}],
    ["list_data_connectors", page],
    ["list_administrative_units", page],
    ["get_ocr_settings", {}],
    ["get_dlp_settings", {}],
    ["get_records_management_settings", {}],
    ["get_dlp_alert_insights", {}],
    ["get_data_connector_status", {}],
    ["get_organization_config", {}],
    ["list_compliance_manager_regulation_templates", page],
    ["list_dlp_edm_schemas", page],
    ["list_ediscovery_role_mappings", page],
    ["get_insider_risk_tenant_status", {}],
    ["get_communication_compliance_service_settings", {}],
    ["list_devices", { page: 2, pageSize: 1 }],
    ["search_activity_explorer", { days: 7, pageSize: 1 }],
    ["get_admin_audit_log_config", {}],
    ["get_audit_status", {}],
    ["get_compliance_posture", {}],
    ["get_tenant_context", {}],
    ["get_tenant_posture", {}],
].map(([operation, args]) => [`purview_${operation}`, operation, args]);
