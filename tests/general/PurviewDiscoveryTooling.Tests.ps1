Describe 'Purview discovery tooling' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\..\build\PurviewSurfaceRegistry.ps1')
    }

    It 'builds a browser capture plan from the registry' {
        $plan = New-PurviewBrowserCapturePlan -RepositoryRoot (Join-Path $PSScriptRoot '..\..') -PlanIds @('portal-bootstrap', 'audit-search', 'home-insights', 'dsi-overview', 'usage-center-premium', 'communication-compliance-settings', 'compliance-alerts', 'endpoint-dlp-settings', 'device-diagnostics-settings', 'userbased-aggregation-settings', 'analytics-settings', 'email-template-settings', 'file-quarantine-settings', 'power-automate-settings', 'jit-protection-settings', 'information-barriers-overview', 'information-barriers-segments', 'information-barriers-policies', 'information-barriers-policy-applications', 'insider-risk-settings', 'ediscovery-settings', 'purview-entra-roles', 'purview-permissions', 'adaptive-scopes', 'administrative-units', 'data-connectors', 'my-data-connectors', 'devices', 'device-health', 'device-packages', 'optical-character-recognition', 'exchange-legacy-admin', 'information-protection-settings', 'trainable-classifiers', 'retention-policies', 'retention-label-policies', 'records-management-settings', 'account-settings', 'data-catalog', 'data-shares', 'ai-settings') -TenantId '11111111-1111-1111-1111-111111111111' -PlaceholderValues @{ ReportDate = '2026-05-30T00:43:09.376Z'; EncodedReportDate = '2026-05-30T00%3A43%3A09.376Z'; ActivityExplorerStartTime = '2026-05-29T07:00:00.000Z'; EncodedActivityExplorerStartTime = '2026-05-29T07%3A00%3A00.000Z'; ActivityExplorerEndTime = '2026-05-31T06:59:59.999Z'; EncodedActivityExplorerEndTime = '2026-05-31T06%3A59%3A59.999Z'; RecommendationStartTime = '2026-04-30T00:43:09.376Z'; EncodedRecommendationStartTime = '2026-04-30T00%3A43%3A09.376Z'; RecommendationEndTime = '2026-05-30T00:43:09.376Z'; EncodedRecommendationEndTime = '2026-05-30T00%3A43%3A09.376Z'; EncodedPurviewForAIOversharingFilter = 'PurviewAIScenario%20eq%20%27P4AIAdhocQuery13%27'; EncodedPurviewForAIComplianceFilter = 'PurviewAIScenario%20eq%20%27P4AIAdhocQuery14%27'; EncodedPurviewForAIDataLeakFilter = 'PurviewAIScenario%20eq%20%27P4AIAdhocQuery15%27' }

        Compare-Object -ReferenceObject @('portal-bootstrap', 'audit-search', 'home-insights', 'dsi-overview', 'usage-center-premium', 'communication-compliance-settings', 'compliance-alerts', 'endpoint-dlp-settings', 'device-diagnostics-settings', 'userbased-aggregation-settings', 'analytics-settings', 'email-template-settings', 'file-quarantine-settings', 'power-automate-settings', 'jit-protection-settings', 'information-barriers-overview', 'information-barriers-segments', 'information-barriers-policies', 'information-barriers-policy-applications', 'insider-risk-settings', 'ediscovery-settings', 'purview-entra-roles', 'purview-permissions', 'adaptive-scopes', 'administrative-units', 'data-connectors', 'my-data-connectors', 'devices', 'device-health', 'device-packages', 'optical-character-recognition', 'exchange-legacy-admin', 'information-protection-settings', 'trainable-classifiers', 'retention-policies', 'retention-label-policies', 'records-management-settings', 'account-settings', 'data-catalog', 'data-shares', 'ai-settings') -DifferenceObject @($plan.PlanIds) | Should -BeNullOrEmpty
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/audit/auditsearch'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/home'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/dsi/overviewpage'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/payAsYouGo/cbill/LicenseUsage'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/cc'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/compliancealerts/compliancealerts'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=UserbasedAggregation'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=AnalyticsSettings'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=EmailTemplates'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=FileQuarantine'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=PowerAutomate'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/informationbarrier/overview'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/informationbarrier/segments'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/informationbarrier/policies'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/informationbarrier/applications'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/insiderriskmgmt'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/application-settings/ediscovery'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/purviewaadpermissions'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/purviewpermissions'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/adaptivescope'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/administrativeUnit'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/dataconnector_allconnectors'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/dataconnector_myconnectors'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/devices'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/reportdeviceshealth'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/deviceonboarding'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/opticalcharacterrecognition'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/datalifecyclemanagement/labelpolicies'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/settings/account'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/datacatalog/governance/main/catalog/home'
        $plan.EntryUris | Should -Contain 'https://purview.microsoft.com/'
        $plan.Requests.AuditSearch | Should -Not -BeNullOrEmpty
        $plan.Requests.ExchangeLegacyAdmin | Should -Not -BeNullOrEmpty
        $plan.Requests.HomeInsights | Should -Not -BeNullOrEmpty
        $plan.Requests.DsiOverview | Should -Not -BeNullOrEmpty
        $plan.Requests.UsageCenterPremium | Should -Not -BeNullOrEmpty
        $plan.Requests.CommunicationComplianceSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.ComplianceAlerts | Should -Not -BeNullOrEmpty
        $plan.Requests.EndpointDlpSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.DeviceDiagnosticsSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.UserbasedAggregation | Should -Not -BeNullOrEmpty
        $plan.Requests.AnalyticsSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.EmailTemplates | Should -Not -BeNullOrEmpty
        $plan.Requests.FileQuarantine | Should -Not -BeNullOrEmpty
        $plan.Requests.PowerAutomate | Should -Not -BeNullOrEmpty
        $plan.Requests.JustInTimeProtectionSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.InformationBarriersOverview | Should -Not -BeNullOrEmpty
        $plan.Requests.InformationBarriersSegments | Should -Not -BeNullOrEmpty
        $plan.Requests.InformationBarriersPolicies | Should -Not -BeNullOrEmpty
        $plan.Requests.InformationBarriersPolicyApplications | Should -Not -BeNullOrEmpty
        $plan.Requests.InsiderRiskSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.EDiscoverySettings | Should -Not -BeNullOrEmpty
        $plan.Requests.PurviewEntraRoles | Should -Not -BeNullOrEmpty
        $plan.Requests.PurviewPermissions | Should -Not -BeNullOrEmpty
        $plan.Requests.AdaptiveScopes | Should -Not -BeNullOrEmpty
        $plan.Requests.AdministrativeUnits | Should -Not -BeNullOrEmpty
        $plan.Requests.DataConnectors | Should -Not -BeNullOrEmpty
        $plan.Requests.MyDataConnectors | Should -Not -BeNullOrEmpty
        $plan.Requests.Devices | Should -Not -BeNullOrEmpty
        $plan.Requests.DeviceHealth | Should -Not -BeNullOrEmpty
        $plan.Requests.DevicePackages | Should -Not -BeNullOrEmpty
        $plan.Requests.OcrSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.RetentionLabelPolicies | Should -Not -BeNullOrEmpty
        $plan.Requests.AccountSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.DataCatalog | Should -Not -BeNullOrEmpty
        $plan.Requests.AISettings | Should -Not -BeNullOrEmpty
        $plan.Requests.PortalAuth.Name | Should -Contain 'GetCachedRoles'
        $plan.Requests.InformationProtectionSettings | Should -Not -BeNullOrEmpty
        $plan.Requests.TrainableClassifiers | Should -Not -BeNullOrEmpty
        $plan.Requests.RetentionPolicies | Should -Not -BeNullOrEmpty
        $plan.Requests.RecordsManagementSettings | Should -Not -BeNullOrEmpty
        (($plan.Requests.AuditSearch | Where-Object Name -eq 'GetAuditLogSearch').Path | Select-Object -Unique) | Should -Be '/apiproxy/adtsch/AuditLogSearch?pageSize=150'
        (($plan.Requests.AuditSearch | Where-Object Name -eq 'GetAuditLogSearch').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'auditsearch@auditlogsearch'
        (($plan.Requests.HomeInsights | Where-Object Name -eq 'GetOverallProtectionStatus').Path | Select-Object -Unique) | Should -Be '/apiproxy/purviewplatform/api/v1/insight/GetOverallProtectionStatus'
        (($plan.Requests.HomeInsights | Where-Object Name -eq 'GetDlpAlertAgentPolicyInsight').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/DlpAlertAgentPolicyInsights?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.HomeInsights | Where-Object Name -eq 'GetOverallProtectionStatus').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'home@purview-platformexperience'
        (($plan.Requests.DsiOverview | Where-Object Name -eq 'GetInvestigation').Path | Select-Object -Unique) | Should -Be '/apiproxy/dsi/api/v1/investigations'
        (($plan.Requests.DsiOverview | Where-Object Name -eq 'GetInvestigation').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'dsiOverview@dsi'
        (($plan.Requests.UsageCenterPremium | Where-Object Name -eq 'GetPremiumUsageSummary').Path | Select-Object -Unique) | Should -Be '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A43%3A09.376Z'
        (($plan.Requests.UsageCenterPremium | Where-Object Name -eq 'GetPremiumUsageSummary').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'licenseUsage@cbill'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePolicy').Path | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Policy?$top=25'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePolicy').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be '/settings/application-settings/communicationcompliance'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationComplianceNoticeTemplate').Path | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/CommunicationTemplate?$top=50'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePrivacySetting').Path | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('Privacy')"
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationComplianceCrossPolicyRemediationSetting').Path | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('CrossPolicyRemediation')"
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePolicyMatchPreservationSetting').Path | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('PolicyMatchPreservation')"
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePrivacySetting').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'settings_appview@scc-runtime'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationComplianceCrossPolicyRemediationSetting').Headers.'x-anchormailbox' | Select-Object -Unique) | Should -Be 'APP:SupervisionPolicy@11111111-1111-1111-1111-111111111111'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePrivacySetting').Headers.'x-anchormailbox' | Select-Object -Unique) | Should -Be 'APP:SupervisionPolicy@11111111-1111-1111-1111-111111111111'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'GetCommunicationCompliancePolicyMatchPreservationSetting').Headers.'x-clientpkgversion' | Select-Object -Unique) | Should -Be '1.1.722.14'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'TestCommunicationComplianceCapability').Method | Select-Object -Unique) | Should -Be 'POST'
        (($plan.Requests.CommunicationComplianceSettings | Where-Object Name -eq 'TestCommunicationComplianceCapability').Body.CBACAlias | Select-Object -Unique) | Should -Be 'CommunicationCompliance'
        (($plan.Requests.ComplianceAlerts | Where-Object Name -eq 'GetProtectionAlert').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/ProtectionAlert?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.ComplianceAlerts | Where-Object Name -eq 'GetProtectionAlert').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'compliancealerts@scc'
        (($plan.Requests.EndpointDlpSettings | Where-Object Name -eq 'GetDlpSetting').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PolicyConfig?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.EndpointDlpSettings | Where-Object Name -eq 'GetDlpSetting').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'settings_appview@scc-runtime'
        (($plan.Requests.DeviceDiagnosticsSettings | Where-Object Name -eq 'GetPurviewEndpointDlpOnDemandDiagnosticsSetting').Path | Select-Object -Unique) | Should -Be '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting'
        (($plan.Requests.DeviceDiagnosticsSettings | Where-Object Name -eq 'GetPurviewEndpointDlpOnDemandDiagnosticsSetting').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.AISettings | Where-Object Name -eq 'GetPurviewForAISetting').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PurviewForAISetting?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.AISettings | Where-Object Name -eq 'GetPurviewForAIComplianceRecommendation').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PurviewForAI?tenantid=11111111-1111-1111-1111-111111111111&filter=PurviewAIScenario%20eq%20%27P4AIAdhocQuery14%27&startTime=2026-04-30T00%3A43%3A09.376Z&endTime=2026-05-30T00%3A43%3A09.376Z'
        (($plan.Requests.AISettings | Where-Object Name -eq 'GetAIBaselineSummary').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be '/'
        (($plan.Requests.UserbasedAggregation | Where-Object Name -eq 'GetDlpAlertAggregationPolicyConfig').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PolicyConfig?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.UserbasedAggregation | Where-Object Name -eq 'GetDlpAlertAggregationPolicyConfig').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=UserbasedAggregation&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.AnalyticsSettings | Where-Object Name -eq 'SearchPurviewActivityExplorer').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/search/LabelAnalyticsActivityData?tenantid=11111111-1111-1111-1111-111111111111&startTime=2026-05-29T07%3A00%3A00.000Z&endTime=2026-05-31T06%3A59%3A59.999Z&StoreType=DataInsightsKusto'
        (($plan.Requests.AnalyticsSettings | Where-Object Name -eq 'SearchPurviewActivityExplorer').Method | Select-Object -Unique) | Should -Be 'POST'
        (($plan.Requests.AnalyticsSettings | Where-Object Name -eq 'SearchPurviewActivityExplorer').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=AnalyticsSettings&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.AnalyticsSettings | Where-Object Name -eq 'SearchPurviewActivityExplorer').Body.PageSize | Select-Object -Unique) | Should -Be 100
        (($plan.Requests.EmailTemplates | Where-Object Name -eq 'GetPurviewDlpEmailTemplate').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/CustomDlpEmailTemplate?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.EmailTemplates | Where-Object Name -eq 'GetPurviewDlpEmailTemplate').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=EmailTemplates&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.FileQuarantine | Where-Object Name -eq 'GetDlpFileQuarantinePolicyConfig').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PolicyConfig?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.FileQuarantine | Where-Object Name -eq 'SearchFileQuarantineSites').Path | Select-Object -Unique) | Should -Be '/apiproxy/msgraph/v1.0/sites?search=&$top=50'
        (($plan.Requests.FileQuarantine | Where-Object Name -eq 'SearchFileQuarantineSites').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=FileQuarantine&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.PowerAutomate | Where-Object Name -eq 'GetPurviewDlpPowerAutomateWorkflow').Path | Select-Object -Unique) | Should -Be "/apiproxy/msflow/environments/~default/flows?`$filter=properties/definitionSummary/triggers/any(t:%20t/api/name%20eq%20'shared_microsoft365compliance'%20and%20t/operationId%20eq%20'OnDlpRuleMatch')&`$top=50"
        (($plan.Requests.PowerAutomate | Where-Object Name -eq 'GetPurviewDlpPowerAutomateWorkflow').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=PowerAutomate&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.JustInTimeProtectionSettings | Where-Object Name -eq 'GetPurviewEndpointDlpJustInTimeProtection').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/JitConfiguration?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.JustInTimeProtectionSettings | Where-Object Name -eq 'GetPurviewEndpointDlpJustInTimeProtection').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings&tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InformationBarriersOverview | Where-Object Name -eq 'GetPurviewInformationBarrierAnalyticsSetting').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/MipAnalyticsTenantSettings?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InformationBarriersOverview | Where-Object Name -eq 'GetPurviewInformationBarrierAnalyticsSetting').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/informationbarrier/overview?tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InformationBarriersSegments | Where-Object Name -eq 'GetPurviewInformationBarrierSegment').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/OrganizationSegment?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InformationBarriersPolicies | Where-Object Name -eq 'GetPurviewInformationBarrierPolicy').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/InformationBarrierPolicy?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InformationBarriersPolicyApplications | Where-Object Name -eq 'GetPurviewInformationBarrierPolicyApplicationStatus').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/InformationBarrierPoliciesApplicationStatus?tenantId=11111111-1111-1111-1111-111111111111&filter=all+eq+true'
        (($plan.Requests.InformationBarriersPolicyApplications | Where-Object Name -eq 'GetPurviewInformationBarrierPolicyApplicationStatus').Headers.Referer | Select-Object -Unique) | Should -Be 'https://purview.microsoft.com/informationbarrier/applications?tid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.InsiderRiskSettings | Where-Object Name -eq 'GetPurviewInsiderRiskTenantStatus').Path | Select-Object -Unique) | Should -Be '/apiproxy/WdatpPublicApi/irm/tenant/status'
        (($plan.Requests.InsiderRiskSettings | Where-Object Name -eq 'GetPurviewInsiderRiskMcasEnabled').Path | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/11111111-1111-1111-1111-111111111111/IsMcasEnabled'
        (($plan.Requests.InsiderRiskSettings | Where-Object Name -eq 'GetPurviewInsiderRiskIndicatorLimit').Headers.'x-aedservice-caller' | Select-Object -Unique) | Should -Be 'InsiderRisk'
        (($plan.Requests.InsiderRiskSettings | Where-Object Name -eq 'GetPurviewInsiderRiskPolicyScoringDefault').Path | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/11111111-1111-1111-1111-111111111111/PolicyScoringDefaults'
        (($plan.Requests.EDiscoverySettings | Where-Object Name -eq 'GetEDiscoveryCase').Path | Select-Object -Unique) | Should -Be '/apiproxy/aedmcc/ediscovery/v1/purviewcases'
        (($plan.Requests.EDiscoverySettings | Where-Object Name -eq 'GetEDiscoveryRoleMapping').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be '/settings/application-settings/ediscovery'
        (($plan.Requests.PurviewEntraRoles | Where-Object Name -eq 'GetPurviewEntraRole').Path | Select-Object -Unique) | Should -Be '/api/m365/platform/permissions/GetAll'
        (($plan.Requests.PurviewEntraRoles | Where-Object Name -eq 'GetPurviewEntraRole').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'purviewaadpermissions@scc'
        (($plan.Requests.PurviewPermissions | Where-Object Name -eq 'GetPurviewRoleGroupDefinition').Path | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinitions'
        (($plan.Requests.PurviewPermissions | Where-Object Name -eq 'GetPurviewRoleDefinition').Path | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/GetRBACRoleDefinitions'
        (($plan.Requests.PurviewPermissions | Where-Object Name -eq 'GetPurviewRoleDefinition').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'purviewpermissions@permission'
        (($plan.Requests.PurviewPermissions | Where-Object Name -eq 'TestPurviewRoleGroupPermission').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'purviewpermissions@permission'
        (($plan.Requests.AdaptiveScopes | Where-Object Name -eq 'GetPurviewAdaptiveScope').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/AdaptiveScope?tenantId=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.AdaptiveScopes | Where-Object Name -eq 'TestPurviewAdaptiveScopePermission').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'adaptivescope@permission'
        (($plan.Requests.AdministrativeUnits | Where-Object Name -eq 'GetPurviewAdministrativeUnit').Path | Select-Object -Unique) | Should -Be '/apiproxy/msgraph/v1.0/directory/administrativeUnits'
        (($plan.Requests.AdministrativeUnits | Where-Object Name -eq 'TestPurviewAdministrativeUnitPermission').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'administrativeUnit@permission'
        (($plan.Requests.DataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorCatalog').Path | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/NativeConnectorSetup/NativeConnectorsInfo?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.Requests.DataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorCatalog').Headers.'x-servicetype' | Select-Object -Unique) | Should -Be 'Ingestion'
        (($plan.Requests.DataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorTenantLicense').Path | Select-Object -Unique) | Should -Be '/apiproxy/dgs/Item/GetTenantLicense'
        (($plan.Requests.MyDataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorProvisioningInfo').Path | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/ConnectorProvisioningInfo?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.Requests.MyDataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorProvisioningInfo').Method | Select-Object -Unique) | Should -Be 'POST'
        (($plan.Requests.MyDataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorProvisioningInfo').Body.TenantName | Select-Object -Unique) | Should -Be 'Contoso'
        (($plan.Requests.MyDataConnectors | Where-Object Name -eq 'GetPurviewDataConnectorJob').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'dataconnector_myconnectors@datagovernance'
        (($plan.Requests.DeviceHealth | Where-Object Name -eq 'GetPurviewDeviceCountLast30Day').Path | Select-Object -Unique) | Should -Be '/apiproxy/mtp/ndr/dlpmachines/count?lookingBackInDays=30'
        (($plan.Requests.DeviceHealth | Where-Object Name -eq 'GetPurviewDeviceUpdatedCountLast1Day').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'reportdeviceshealth@mip'
        (($plan.Requests.ExchangeLegacyAdmin | Where-Object Name -eq 'GetExchangeRetentionPolicyAdminCommand').Path | Select-Object -Unique) | Should -Be '/apiproxy/admin/beta/11111111-1111-1111-1111-111111111111/InvokeCommand/'
        (($plan.Requests.ExchangeLegacyAdmin | Where-Object Name -eq 'GetExchangeRetentionPolicyAdminCommand').Headers.'x-clientpage' | Select-Object -Unique) | Should -Be 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
        (($plan.Requests.ExchangeLegacyAdmin | Where-Object Name -eq 'GetExchangeRetentionPolicyAdminCommand').Body.CmdletInput.CmdletName | Select-Object -Unique) | Should -Be 'Get-RetentionPolicy'
        $plan.MutationFlows | Should -Not -BeNullOrEmpty
        (($plan.MutationFlows | Where-Object Name -eq 'EndpointDlpFileExtensionGroupFlow').FlowType | Select-Object -Unique) | Should -Be 'FileExtensionGroup'
        (($plan.MutationFlows | Where-Object Name -eq 'EndpointDlpPrinterGroupFlow').AddDialogLabel | Select-Object -Unique) | Should -Be 'Add printer to group'
        (($plan.MutationFlows | Where-Object Name -eq 'EndpointDlpRemovableMediaGroupFlow').DeviceTypeOption | Select-Object -Unique) | Should -Be 'Removable USB'
        $plan.Requests.AdaptiveScopes | Should -HaveCount 2
        (($plan.Requests.InformationProtectionSettings | Where-Object Name -eq 'GetSensitivityLabel').Path | Select-Object -Unique) | Should -Be "/apiproxy/di/find/Label?filter=SkipValidation%20eq%20%27true%27&tenantid=11111111-1111-1111-1111-111111111111"
        (($plan.Requests.InformationProtectionSettings | Where-Object Name -eq 'GetDlpSetting').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PolicyConfig?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.TrainableClassifiers | Where-Object Name -eq 'GetTrainableClassifierMetadata').Path | Select-Object -Unique) | Should -Be '/apiproxy/gws/ipmlservice/CategoryTrainingModel/ModelMetadata?type=GlobalOOB%2CCustomizedOOB%2CCategoryModel'
        (($plan.Requests.RetentionPolicies | Where-Object Name -eq 'GetRetentionPolicy').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/RetentionCompliancePolicy?filter=RetentionRuleTypes%20eq%20True&tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.RetentionLabelPolicies | Where-Object Name -eq 'GetRetentionLabelPolicy').Path | Select-Object -Unique) | Should -Be '/apiproxy/di/find/RetentionCompliancePolicy?tenantid=11111111-1111-1111-1111-111111111111'
        (($plan.Requests.RecordsManagementSettings | Where-Object Name -eq 'GetRecordsManagementAdvancedRecordVersioningDisabled').Path | Select-Object -Unique) | Should -Be '/apiproxy/spo/default/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetAdvancedRecordVersioningDisabled/'
        (($plan.Requests.AccountSettings | Where-Object Name -eq 'GetPurviewAccountDetail').Path | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/account?api-version=2019-11-01-preview'
        (($plan.Requests.AccountSettings | Where-Object Name -eq 'GetPurviewAccountPermission').ServiceType | Select-Object -Unique) | Should -Be '73c2949e-da2d-457a-9607-fcc665198967'
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'GetPurviewCollectionPermission').Path | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/api/gateway/collections/actions/me'
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'GetPurviewCatalogTypeDefinition').Path | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'GetPurviewCatalogTypeDefinition').ServiceType | Select-Object -Unique) | Should -Be '73c2949e-da2d-457a-9607-fcc665198967'
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'GetPurviewCatalogOverview').Body.limit | Select-Object -Unique) | Should -Be 0
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'SearchPurviewCatalog').Path | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/catalog/api/search/query?api-version=2023-02-01-preview&includeTermHierarchy=false'
        (($plan.Requests.DataCatalog | Where-Object Name -eq 'SearchPurviewCatalog').Body.keywords | Select-Object -Unique) | Should -Be 'azure'
    }

    It 'builds a discovery plan with tracked prefixes and known requests' {
        $plan = New-PurviewDiscoveryPlan -RepositoryRoot (Join-Path $PSScriptRoot '..\..') -PlanIds @('audit-search', 'home-insights', 'dsi-overview', 'usage-center-premium', 'communication-compliance-settings', 'compliance-alerts', 'dlp-settings', 'endpoint-dlp-settings', 'insider-risk-settings', 'ediscovery-settings', 'purview-entra-roles', 'purview-permissions', 'adaptive-scopes', 'administrative-units', 'data-connectors', 'my-data-connectors', 'devices', 'device-health', 'device-packages', 'optical-character-recognition', 'exchange-legacy-admin', 'information-protection-settings', 'trainable-classifiers', 'retention-labels', 'retention-policies', 'retention-label-policies', 'records-management-settings', 'account-settings', 'data-catalog', 'data-shares', 'ai-settings') -TenantId '11111111-1111-1111-1111-111111111111'

        $plan.TrackedPrefixes | Should -Contain '/api/'
        $plan.TrackedPrefixes | Should -Contain '/apiproxy/'
        $plan.TrackedPrefixes | Should -Contain 'https://api.purview-service.microsoft.com/'
        ($plan.Routes | Where-Object Name -eq 'AuditSearch').PlanIds | Should -Contain 'audit-search'
        ($plan.Routes | Where-Object Name -eq 'HomeInsights').PlanIds | Should -Contain 'home-insights'
        ($plan.Routes | Where-Object Name -eq 'DsiOverview').PlanIds | Should -Contain 'dsi-overview'
        ($plan.Routes | Where-Object Name -eq 'UsageCenterPremium').PlanIds | Should -Contain 'usage-center-premium'
        ($plan.Routes | Where-Object Name -eq 'CommunicationComplianceSettings').PlanIds | Should -Contain 'communication-compliance-settings'
        ($plan.Routes | Where-Object Name -eq 'ComplianceAlerts').PlanIds | Should -Contain 'compliance-alerts'
        ($plan.Routes | Where-Object Name -eq 'DlpSettings').PlanIds | Should -Contain 'dlp-settings'
        ($plan.Routes | Where-Object Name -eq 'EndpointDlpSettings').PlanIds | Should -Contain 'endpoint-dlp-settings'
        ($plan.Routes | Where-Object Name -eq 'InsiderRiskSettings').PlanIds | Should -Contain 'insider-risk-settings'
        ($plan.Routes | Where-Object Name -eq 'EDiscoverySettings').PlanIds | Should -Contain 'ediscovery-settings'
        ($plan.Routes | Where-Object Name -eq 'PurviewEntraRoles').PlanIds | Should -Contain 'purview-entra-roles'
        ($plan.Routes | Where-Object Name -eq 'PurviewPermissions').PlanIds | Should -Contain 'purview-permissions'
        ($plan.Routes | Where-Object Name -eq 'AdaptiveScopes').PlanIds | Should -Contain 'adaptive-scopes'
        ($plan.Routes | Where-Object Name -eq 'AdministrativeUnits').PlanIds | Should -Contain 'administrative-units'
        ($plan.Routes | Where-Object Name -eq 'DataConnectors').PlanIds | Should -Contain 'data-connectors'
        ($plan.Routes | Where-Object Name -eq 'MyDataConnectors').PlanIds | Should -Contain 'my-data-connectors'
        ($plan.Routes | Where-Object Name -eq 'Devices').PlanIds | Should -Contain 'devices'
        ($plan.Routes | Where-Object Name -eq 'DeviceHealth').PlanIds | Should -Contain 'device-health'
        ($plan.Routes | Where-Object Name -eq 'DevicePackages').PlanIds | Should -Contain 'device-packages'
        ($plan.Routes | Where-Object Name -eq 'OcrSettings').PlanIds | Should -Contain 'optical-character-recognition'
        ($plan.Routes | Where-Object Name -eq 'ExchangeLegacyAdmin').PlanIds | Should -Contain 'exchange-legacy-admin'
        ($plan.Routes | Where-Object Name -eq 'InformationProtectionSettings').PlanIds | Should -Contain 'information-protection-settings'
        ($plan.Routes | Where-Object Name -eq 'TrainableClassifiers').PlanIds | Should -Contain 'trainable-classifiers'
        ($plan.Routes | Where-Object Name -eq 'RetentionLabels').PlanIds | Should -Contain 'retention-labels'
        ($plan.Routes | Where-Object Name -eq 'RetentionPolicies').PlanIds | Should -Contain 'retention-policies'
        ($plan.Routes | Where-Object Name -eq 'RetentionLabelPolicies').PlanIds | Should -Contain 'retention-label-policies'
        ($plan.Routes | Where-Object Name -eq 'RecordsManagementSettings').PlanIds | Should -Contain 'records-management-settings'
        ($plan.Routes | Where-Object Name -eq 'AccountSettings').PlanIds | Should -Contain 'account-settings'
        ($plan.Routes | Where-Object Name -eq 'DataCatalog').PlanIds | Should -Contain 'data-catalog'
        ($plan.Routes | Where-Object Name -eq 'DataShares').PlanIds | Should -Contain 'data-shares'
        ($plan.Routes | Where-Object Name -eq 'AISettingsCandidates').PlanIds | Should -Contain 'ai-settings'
        (($plan.KnownRequests | Where-Object Name -eq 'GetAuditLogSearch').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/adtsch/AuditLogSearch?pageSize=150'
        (($plan.KnownRequests | Where-Object Name -eq 'GetDlpComplianceRule').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/DlpComplianceRule?filter=Lite%20eq%20true&tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetOverallProtectionStatus').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/purviewplatform/api/v1/insight/GetOverallProtectionStatus'
        (($plan.KnownRequests | Where-Object Name -eq 'GetDlpAlertAgentPolicyInsight').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/DlpAlertAgentPolicyInsights?tenantId={TenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetInvestigation').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/dsi/api/v1/investigations'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPremiumUsageSummary').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date={EncodedReportDate}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationComplianceServiceSetting').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/ServiceSettings'
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationComplianceNoticeTemplate').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/CommunicationTemplate?$top=50'
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationCompliancePolicy').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Policy?$top=25'
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationComplianceCrossPolicyRemediationSetting').PathTemplate | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('CrossPolicyRemediation')"
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationCompliancePolicyMatchPreservationSetting').PathTemplate | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('PolicyMatchPreservation')"
        (($plan.KnownRequests | Where-Object Name -eq 'GetCommunicationCompliancePrivacySetting').PathTemplate | Select-Object -Unique) | Should -Be "/apiproxy/gws/CommsComplianceService/api/v1/Supervision/Setting('Privacy')"
        (($plan.KnownRequests | Where-Object Name -eq 'TestCommunicationComplianceCapability').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/CommsComplianceService/api/v1/Supervision/CBAC/'
        (($plan.KnownRequests | Where-Object Name -eq 'GetProtectionAlert').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/ProtectionAlert?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewInsiderRiskMcasEnabled').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/{TenantId}/IsMcasEnabled'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewInsiderRiskIndicatorLimit').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/{TenantId}/ExtensibleIndicators/limits'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewInsiderRiskCustomIndicator').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/{TenantId}/ExtensibleIndicators?$filter=(inputConfig%2FType%20eq%20%27UserDefinedDetection%27)&$top=200&includeDeleted=false&pageSize=200&type=UserDefinedDetection'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewInsiderRiskPolicyScoringDefault').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/insiderrisk/insiderrisk/api/v1.0/{TenantId}/PolicyScoringDefaults'
        (($plan.KnownRequests | Where-Object Name -eq 'GetEDiscoveryRoleMapping').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/aedmcc/ediscovery/v1/getEDiscoveryRolesMapping'
        (($plan.KnownRequests | Where-Object Name -eq 'GetEDiscoveryCase').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/aedmcc/ediscovery/v1/purviewcases'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewEntraRole').PathTemplate | Select-Object -Unique) | Should -Be '/api/m365/platform/permissions/GetAll'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewRoleGroupDefinition').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinitions'
        (($plan.KnownRequests | Where-Object Name -eq 'TestPurviewRoleGroupPermission').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewAdaptiveScope').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/AdaptiveScope?tenantId={TenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'TestPurviewAdaptiveScopePermission').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewAdministrativeUnit').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/msgraph/v1.0/directory/administrativeUnits'
        (($plan.KnownRequests | Where-Object Name -eq 'TestPurviewAdministrativeUnitPermission').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDataConnectorCatalog').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/NativeConnectorSetup/NativeConnectorsInfo?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDataConnectorTenantLicense').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/dgs/Item/GetTenantLicense'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDataConnectorProvisioningInfo').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/ConnectorProvisioningInfo?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDataConnectorLicenseStatus').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/NativeConnectorJob/hasValidLicense?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDataConnectorJob').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/Ingestion/NativeConnectorJob?correlationId=00000000-0000-0000-0000-000000000000&locale=en-us'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDeviceUpdatedCountLast1Day').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/mtp/ndr/dlpmachines/count?lookingBackInDays=1&configurationStatus=Updated'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewDeviceCountLast30Day').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/mtp/ndr/dlpmachines/count?lookingBackInDays=30'
        (($plan.KnownRequests | Where-Object Name -eq 'GetExchangeRetentionTagAdminCommand').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/admin/beta/{TenantId}/InvokeCommand/'
        ($plan.KnownRequests | Where-Object PlanId -eq 'adaptive-scopes') | Should -HaveCount 2
        (($plan.KnownRequests | Where-Object Name -eq 'GetSensitivityLabelPolicy').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/LabelPolicy?filter=SkipBindings%20eq%20true%20AND%20SkipScopes%20eq%20true&tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetDlpSetting').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PolicyConfig?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetTrainableClassifierModel').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/gws/ipmlservice/CategoryTrainingModel/getAll'
        (($plan.KnownRequests | Where-Object Name -eq 'GetRetentionLabel').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/ComplianceTag?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetRetentionLabelPolicy').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/RetentionCompliancePolicy?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetRetentionPolicy').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/RetentionCompliancePolicy?filter=RetentionRuleTypes%20eq%20True&tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetAppRetentionPolicy').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/AppRetentionCompliancePolicy?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewForAISetting').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PurviewForAISetting?tenantid={EncodedTenantId}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewForAIComplianceRecommendation').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/di/find/PurviewForAI?tenantid={EncodedTenantId}&filter={EncodedPurviewForAIComplianceFilter}&startTime={EncodedRecommendationStartTime}&endTime={EncodedRecommendationEndTime}'
        (($plan.KnownRequests | Where-Object Name -eq 'GetRecordsManagementMetadataEditBlockingEnabled').PathTemplate | Select-Object -Unique) | Should -Be '/apiproxy/spo/default/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetMetadataEditBlockingEnabled/'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewAccountFeature').PathTemplate | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/account/features?api-version=2019-11-01-preview'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewCollectionPermission').PathTemplate | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/api/gateway/collections/actions/me'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewCatalogTypeDefinition').PathTemplate | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
        (($plan.KnownRequests | Where-Object Name -eq 'GetPurviewCatalogOverview').PathTemplate | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/catalog/api/search/query?api-version=2023-02-01-preview'
        (($plan.KnownRequests | Where-Object Name -eq 'SearchPurviewCatalog').PathTemplate | Select-Object -Unique) | Should -Be 'https://api.purview-service.microsoft.com/catalog/api/search/query?api-version=2023-02-01-preview&includeTermHierarchy=false'
    }

    It 'rejects an admin write disguised as a read in the registry' {
        $registry = Import-PurviewSurfaceRegistry
        $plan = $registry.playwrightPlans | Where-Object id -eq 'exchange-legacy-admin'
        $request = $plan.groups.requests | Where-Object name -eq 'GetJournalRuleAdminCommand'
        $request.body.CmdletInput.CmdletName = 'Set-JournalRule'
        { Assert-PurviewSurfaceRegistry -Registry $registry } | Should -Throw '*UnsafeAdminReplay*'
    }

    It 'preserves <Count> cookies from a top-level array' -TestCases @(
        @{ Count = 1 }
        @{ Count = 2 }
    ) {
        param($Count)
        $jar = Join-Path $TestDrive 'array.json'
        $state = Join-Path $TestDrive 'state.json'
        $cookies = @(1..$Count | ForEach-Object {
            @{ name = "fixture$_"; value = 'synthetic'; domain = 'purview.microsoft.com' }
        })
        ConvertTo-Json -InputObject $cookies | Set-Content -LiteralPath $jar
        & (Join-Path $PSScriptRoot '../../build/export-purview-playwright-storage-state.ps1') -CookieJarPath $jar -OutputPath $state -MetadataPath (Join-Path $TestDrive 'meta.json') | Out-Null
        $result = Get-Content -Raw -LiteralPath $state | ConvertFrom-Json
        ($result.cookies -is [array]) | Should -BeTrue
        $result.cookies | Should -HaveCount $Count
        $result.cookies[0].name | Should -Be 'fixture1'
    }

    It 'distinguishes an empty cookie array from an invalid bare object' {
        $jar = Join-Path $TestDrive 'empty.json'
        $export = Join-Path $PSScriptRoot '../../build/export-purview-playwright-storage-state.ps1'
        $paths = @{ CookieJarPath = $jar; OutputPath = "$TestDrive/state.json"; MetadataPath = "$TestDrive/meta.json" }
        '[]' | Set-Content -LiteralPath $jar
        { & $export @paths } | Should -Throw '*does not contain any Purview or Entra cookies*'
        '{"name":"fixture","domain":"purview.microsoft.com"}' | Set-Content -LiteralPath $jar
        { & $export @paths } | Should -Throw '*must be a cookie array*'
    }

    It 'exports a minimal Playwright storage state from an sccauth cookie' {
        $storageStatePath = Join-Path $TestDrive 'purview-storage.json'
        $metadataPath = Join-Path $TestDrive 'purview-storage-metadata.json'

        & (Join-Path $PSScriptRoot '..\..\build\export-purview-playwright-storage-state.ps1') -SccAuth 'cookie-value' -OutputPath $storageStatePath -MetadataPath $metadataPath -TenantId '11111111-1111-1111-1111-111111111111' | Out-Null

        $storageState = Get-Content -LiteralPath $storageStatePath -Raw | ConvertFrom-Json -Depth 20
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -Depth 20

        $storageState.cookies | Should -HaveCount 1
        $storageState.cookies[0].name | Should -Be 'sccauth'
        $storageState.cookies[0].domain | Should -Be 'purview.microsoft.com'
        $metadata.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
        $metadata.SourceType | Should -Be 'SccAuth'
    }

    It 'exports a filtered Playwright storage state from a cookie jar' {
        $storageStatePath = Join-Path $TestDrive 'purview-storage.json'
        $metadataPath = Join-Path $TestDrive 'purview-storage-metadata.json'
        $cookieJarPath = Join-Path $TestDrive 'cookie-jar.json'

        @(
            @{
                name = 'sccauth'
                value = 'portal-cookie'
                domain = 'purview.microsoft.com'
                path = '/'
                expires = -1
                httpOnly = $true
                secure = $true
                sameSite = 'None'
            }
            @{
                name = 'ESTSAUTH'
                value = 'entra-cookie'
                domain = '.login.microsoftonline.com'
                path = '/'
                expires = -1
                httpOnly = $true
                secure = $true
                sameSite = 'None'
            }
            @{
                name = 'UnrelatedCookie'
                value = 'ignored'
                domain = '.bing.com'
                path = '/'
                expires = -1
                httpOnly = $false
                secure = $false
                sameSite = 'Lax'
            }
        ) | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $cookieJarPath -Encoding utf8

        & (Join-Path $PSScriptRoot '..\..\build\export-purview-playwright-storage-state.ps1') -CookieJarPath $cookieJarPath -OutputPath $storageStatePath -MetadataPath $metadataPath -TenantId '11111111-1111-1111-1111-111111111111' | Out-Null

        $storageState = Get-Content -LiteralPath $storageStatePath -Raw | ConvertFrom-Json -Depth 20
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -Depth 20

        $storageState.cookies | Should -HaveCount 2
        ($storageState.cookies.name | Sort-Object) | Should -Be @('ESTSAUTH', 'sccauth')
        $metadata.SourceType | Should -Be 'CookieJar'
        $metadata.SourcePath | Should -Be $cookieJarPath
    }

    It 'exports discovery and capture plan artifacts' {
        $discoveryPlanPath = Join-Path $TestDrive 'purview-discovery-plan.json'
        $capturePlanPath = Join-Path $TestDrive 'purview-capture-plan.json'

        $result = & (Join-Path $PSScriptRoot '..\..\build\export-purview-discovery-plan.ps1') -PlanIds @('portal-bootstrap') -TenantId '11111111-1111-1111-1111-111111111111' -DiscoveryPlanPath $discoveryPlanPath -CapturePlanPath $capturePlanPath

        (Test-Path -LiteralPath $discoveryPlanPath) | Should -BeTrue
        (Test-Path -LiteralPath $capturePlanPath) | Should -BeTrue
        $result.CapturePlan.PlanIds | Should -Be @('portal-bootstrap')
        $result.DiscoveryPlan.Routes.Name | Should -Contain 'PortalBootstrap'
    }

    It 'runs the capture workflow through a Playwright spec' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $runtimeRoot = Join-Path $TestDrive 'runtime'
        $storageStatePath = Join-Path $TestDrive 'storage-state.json'
        $global:npxCalls = @()

        $null = New-Item -Path (Join-Path $runtimeRoot 'node_modules\playwright') -ItemType Directory -Force
        '{"cookies":[],"origins":[]}' | Set-Content -LiteralPath $storageStatePath -Encoding utf8

        function global:npx {
            param([Parameter(ValueFromRemainingArguments = $true)] $Arguments)
            $global:npxCalls = @($Arguments)
            $global:LASTEXITCODE = 0
        }

        try {
            $result = & (Join-Path $PSScriptRoot '..\..\build\run-purview-browser-capture.ps1') -PlanIds @('portal-bootstrap') -TenantId '11111111-1111-1111-1111-111111111111' -StorageStatePath $storageStatePath -ArtifactRoot $artifactRoot -RuntimeRoot $runtimeRoot -ExecuteMutationFlows

            $result.SpecPath | Should -Match 'purview-browser-capture\.spec\.js$'
            $result.ConfigPath | Should -Match 'playwright\.discovery\.config\.js$'
            $result.ExecuteMutationFlows | Should -BeTrue
            (Test-Path -LiteralPath $result.DiscoveryPlanPath) | Should -BeTrue
            (Test-Path -LiteralPath $result.CapturePlanPath) | Should -BeTrue
            $global:npxCalls -join ' ' | Should -Match 'playwright test'
            $global:npxCalls | Should -Contain 'purview-browser-capture\.spec\.js$'
            $global:npxCalls | Should -Contain 'build/playwright.discovery.config.js'
        }
        finally {
            Remove-Item Function:\global:npx -ErrorAction SilentlyContinue
            Remove-Variable -Name npxCalls -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'builds Playwright storage state from a cookie jar when one is provided' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $runtimeRoot = Join-Path $TestDrive 'runtime'
        $cookieJarPath = Join-Path $TestDrive 'cookie-jar.json'
        $global:npxCalls = @()

        $null = New-Item -Path (Join-Path $runtimeRoot 'node_modules\playwright') -ItemType Directory -Force
        @(
            @{
                name = 'sccauth'
                value = 'portal-cookie'
                domain = 'purview.microsoft.com'
                path = '/'
                expires = -1
                httpOnly = $true
                secure = $true
                sameSite = 'None'
            }
            @{
                name = 'ESTSAUTH'
                value = 'entra-cookie'
                domain = '.login.microsoftonline.com'
                path = '/'
                expires = -1
                httpOnly = $true
                secure = $true
                sameSite = 'None'
            }
        ) | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $cookieJarPath -Encoding utf8

        function global:npx {
            param([Parameter(ValueFromRemainingArguments = $true)] $Arguments)
            $global:npxCalls = @($Arguments)
            $global:LASTEXITCODE = 0
        }

        try {
            $result = & (Join-Path $PSScriptRoot '..\..\build\run-purview-browser-capture.ps1') -PlanIds @('portal-bootstrap') -TenantId '11111111-1111-1111-1111-111111111111' -CookieJarPath $cookieJarPath -ArtifactRoot $artifactRoot -RuntimeRoot $runtimeRoot
            $storageState = Get-Content -LiteralPath $result.StorageStatePath -Raw | ConvertFrom-Json -Depth 20

            $storageState.cookies | Should -HaveCount 2
            $storageState.cookies.name | Should -Contain 'sccauth'
            $storageState.cookies.name | Should -Contain 'ESTSAUTH'
            $global:npxCalls -join ' ' | Should -Match 'playwright test'
        }
        finally {
            Remove-Item Function:\global:npx -ErrorAction SilentlyContinue
            Remove-Variable -Name npxCalls -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'isolates explicit <Mode> inputs and restores the environment after child exit <ExitCode>' -TestCases @(
        @{ Mode = 'storage'; ExitCode = 0 }
        @{ Mode = 'storage'; ExitCode = 7 }
        @{ Mode = 'profile'; ExitCode = 0 }
        @{ Mode = 'profile'; ExitCode = 7 }
    ) {
        $runtimeRoot = Join-Path $TestDrive 'runtime'
        $profilePath = Join-Path $TestDrive 'disposable-profile'
        $inheritedProfilePath = Join-Path $TestDrive 'inherited-profile'
        $storagePath = Join-Path $TestDrive 'storage-state.json'
        $null = New-Item -Path (Join-Path $runtimeRoot 'node_modules\playwright'), $profilePath, $inheritedProfilePath -ItemType Directory -Force
        '{"cookies":[],"origins":[]}' | Set-Content -LiteralPath $storagePath -Encoding utf8

        $inherited = @{
            NODE_PATH                         = ''
            PURVIEW_PLAYWRIGHT_STORAGE        = Join-Path $TestDrive 'inherited-storage.json'
            PURVIEW_PLAYWRIGHT_METADATA       = ''
            PURVIEW_DISCOVERY_PLAN            = 'inherited-discovery-plan'
            PURVIEW_CAPTURE_PLAN              = 'inherited-capture-plan'
            PURVIEW_CAPTURE_OUTPUT            = $null
            PURVIEW_BROWSER_CHANNEL           = 'inherited-channel'
            PURVIEW_BROWSER_HEADED            = 'inherited-headed'
            PURVIEW_CAPTURE_INCLUDE_MUTATIONS = 'inherited-mutation-setting'
            PURVIEW_BROWSER_USER_DATA_DIR     = $inheritedProfilePath
            PURVIEW_BROWSER_PROFILE_DIRECTORY = 'InheritedProfile'
        }
        $original = @{}
        $seeded = @{}
        $childEnvironment = @{}
        $previousExitCode = Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly -ErrorAction Ignore
        foreach ($name in $inherited.Keys) {
            $original[$name] = [Environment]::GetEnvironmentVariable($name)
        }

        function npx {
            foreach ($name in $inherited.Keys) {
                $childEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
            }
            $global:LASTEXITCODE = $ExitCode
        }

        try {
            foreach ($name in $inherited.Keys) {
                Set-Item -LiteralPath "Env:$name" -Value $inherited[$name]
                $seeded[$name] = [Environment]::GetEnvironmentVariable($name)
            }

            $captureArguments = @{
                PlanIds      = @('portal-bootstrap')
                TenantId     = '11111111-1111-1111-1111-111111111111'
                ArtifactRoot = Join-Path $TestDrive 'isolated-artifacts'
                RuntimeRoot  = $runtimeRoot
            }
            if ($Mode -eq 'profile') {
                $captureArguments.BrowserUserDataDir = $profilePath
                $captureArguments.BrowserProfileDirectory = 'ExplicitProfile'
            }
            else {
                $captureArguments.StorageStatePath = $storagePath
            }

            $runnerPath = Join-Path $PSScriptRoot '..\..\build\run-purview-browser-capture.ps1'
            if ($ExitCode -eq 0) {
                $null = & $runnerPath @captureArguments
            }
            else {
                { & $runnerPath @captureArguments } | Should -Throw "*failed with exit code $ExitCode*"
            }

            $childEnvironment.Count | Should -Be $inherited.Count
            if ($Mode -eq 'profile') {
                ($null -eq $childEnvironment.PURVIEW_PLAYWRIGHT_STORAGE) | Should -BeTrue
                $childEnvironment.PURVIEW_BROWSER_USER_DATA_DIR | Should -Be $profilePath
                $childEnvironment.PURVIEW_BROWSER_PROFILE_DIRECTORY | Should -Be 'ExplicitProfile'
            }
            else {
                $childEnvironment.PURVIEW_PLAYWRIGHT_STORAGE | Should -Be $storagePath
                ($null -eq $childEnvironment.PURVIEW_BROWSER_USER_DATA_DIR) | Should -BeTrue
                ($null -eq $childEnvironment.PURVIEW_BROWSER_PROFILE_DIRECTORY) | Should -BeTrue
            }
            foreach ($name in $inherited.Keys) {
                $restored = [Environment]::GetEnvironmentVariable($name)
                ($seeded[$name] -ceq $restored) | Should -BeTrue -Because "$name should be restored exactly"
            }
        }
        finally {
            foreach ($name in $inherited.Keys) {
                Set-Item -LiteralPath "Env:$name" -Value $original[$name]
            }
            if ($null -eq $previousExitCode) {
                Remove-Variable -Name LASTEXITCODE -Scope Global -ErrorAction Ignore
            }
            else {
                $global:LASTEXITCODE = $previousExitCode
            }
        }
    }

    It 'runs the capture workflow against an existing browser user-data directory' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $runtimeRoot = Join-Path $TestDrive 'runtime'
        $userDataDir = Join-Path $TestDrive 'edge-user-data'
        $global:npxCalls = @()

        $null = New-Item -Path (Join-Path $runtimeRoot 'node_modules\playwright') -ItemType Directory -Force
        $null = New-Item -Path $userDataDir -ItemType Directory -Force

        function global:npx {
            param([Parameter(ValueFromRemainingArguments = $true)] $Arguments)
            $global:npxCalls = @($Arguments)
            $global:LASTEXITCODE = 0
        }

        try {
            $result = & (Join-Path $PSScriptRoot '..\..\build\run-purview-browser-capture.ps1') -PlanIds @('portal-bootstrap') -TenantId '11111111-1111-1111-1111-111111111111' -BrowserUserDataDir $userDataDir -BrowserProfileDirectory 'Default' -ArtifactRoot $artifactRoot -RuntimeRoot $runtimeRoot

            $result.BrowserUserDataDir | Should -Be $userDataDir
            $result.BrowserProfileDirectory | Should -Be 'Default'
            $result.StorageStatePath | Should -BeNullOrEmpty
            $global:npxCalls -join ' ' | Should -Match 'playwright test'
        }
        finally {
            Remove-Item Function:\global:npx -ErrorAction SilentlyContinue
            Remove-Variable -Name npxCalls -Scope Global -ErrorAction SilentlyContinue
        }
    }
}
