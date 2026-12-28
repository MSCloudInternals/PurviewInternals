Describe 'Purview surface registry' {
    It 'passes the build-time registry validation helper' {
        . (Join-Path $PSScriptRoot '..\..\build\PurviewSurfaceRegistry.ps1')
        $result = Test-PurviewSurfaceRegistry -RepositoryRoot (Join-Path $PSScriptRoot '..\..')
        $result.IsValid | Should -BeTrue
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'registers the verified overview, connector and Graph reads as stable proxy routes' {
        $routes = Get-PurviewDiscoveryRoute -Surface Proxy -StableOnly
        foreach ($name in @(
            'GetPurviewInsiderRiskActivityAggregate', 'GetPurviewInsiderRiskAgentRiskAggregate',
            'GetPurviewMcasAppConnector', 'GetPurviewSubscribedSku', 'GetPurviewDirectoryRole',
            'GetPurviewServiceAnnouncementMessage', 'GetPurviewConditionalAccessPolicy'
        )) {
            $route = $routes | Where-Object name -eq $name
            $route.method | Should -BeExactly 'GET'
            $route.family | Should -BeExactly $route.path.Split('/')[1]
            $route.confidence | Should -Be 'high'
            $route.evidence | Should -Be 'nodoc-purview-live-http-200'
        }
    }

    It 'includes audit, alerts, home, DSI, premium usage, account, catalog, classifier, Communication Compliance, endpoint DLP, device diagnostics, DLP alert aggregation, DLP analytics, DLP email templates, DLP file quarantine, DLP Power Automate, endpoint JIT, Information Barriers, Insider Risk, eDiscovery, Entra roles, permissions, adaptive scopes, administrative units, data connectors, my data connectors, device health, Exchange legacy, retention, records, and information protection capture plans while retaining the AI baseline candidate' {
        $registry = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\build\metadata\purview-surface-registry.json') -Raw | ConvertFrom-Json -Depth 100
        ($registry.playwrightPlans | Where-Object id -eq 'audit-search').groups.requests.name | Should -Contain 'GetAuditLogSearch'
        ($registry.playwrightPlans | Where-Object id -eq 'audit-search').groups.requests.name | Should -Contain 'GetAuditEnabled'
        ($registry.playwrightPlans | Where-Object id -eq 'compliance-alerts').groups.requests.name | Should -Contain 'GetProtectionAlert'
        ($registry.playwrightPlans | Where-Object id -eq 'home-insights').groups.requests.name | Should -Contain 'GetOverallProtectionStatus'
        ($registry.playwrightPlans | Where-Object id -eq 'home-insights').groups.requests.name | Should -Contain 'GetDlpAlertAgentPolicyInsight'
        ($registry.playwrightPlans | Where-Object id -eq 'dsi-overview').groups.requests.name | Should -Contain 'GetInvestigation'
        ($registry.playwrightPlans | Where-Object id -eq 'usage-center-premium').groups.requests.name | Should -Contain 'GetPremiumUsageSummary'
        ($registry.playwrightPlans | Where-Object id -eq 'usage-center-premium').groups.requests.name | Should -Contain 'GetPremiumUsageLicenseBreakdown'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationCompliancePolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationComplianceServiceSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationComplianceNoticeTemplate'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationComplianceCrossPolicyRemediationSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationCompliancePolicyMatchPreservationSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'GetCommunicationCompliancePrivacySetting'
        ($registry.playwrightPlans | Where-Object id -eq 'communication-compliance-settings').groups.requests.name | Should -Contain 'TestCommunicationComplianceCapability'
        ($registry.playwrightPlans | Where-Object id -eq 'insider-risk-settings').groups.requests.name | Should -Contain 'GetPurviewInsiderRiskTenantStatus'
        ($registry.playwrightPlans | Where-Object id -eq 'insider-risk-settings').groups.requests.name | Should -Contain 'GetPurviewInsiderRiskMcasEnabled'
        ($registry.playwrightPlans | Where-Object id -eq 'insider-risk-settings').groups.requests.name | Should -Contain 'GetPurviewInsiderRiskIndicatorLimit'
        ($registry.playwrightPlans | Where-Object id -eq 'insider-risk-settings').groups.requests.name | Should -Contain 'GetPurviewInsiderRiskCustomIndicator'
        ($registry.playwrightPlans | Where-Object id -eq 'insider-risk-settings').groups.requests.name | Should -Contain 'GetPurviewInsiderRiskPolicyScoringDefault'
        ($registry.playwrightPlans | Where-Object id -eq 'ediscovery-settings').groups.requests.name | Should -Contain 'GetEDiscoveryRoleMapping'
        ($registry.playwrightPlans | Where-Object id -eq 'ediscovery-settings').groups.requests.name | Should -Contain 'GetEDiscoveryCase'
        ($registry.playwrightPlans | Where-Object id -eq 'purview-entra-roles').groups.requests.name | Should -Contain 'GetPurviewEntraRole'
        ($registry.playwrightPlans | Where-Object id -eq 'purview-permissions').groups.requests.name | Should -Contain 'GetPurviewRoleGroupDefinition'
        ($registry.playwrightPlans | Where-Object id -eq 'purview-permissions').groups.requests.name | Should -Contain 'GetPurviewRoleDefinition'
        ($registry.playwrightPlans | Where-Object id -eq 'purview-permissions').groups.requests.name | Should -Contain 'TestPurviewRoleGroupPermission'
        ($registry.playwrightPlans | Where-Object id -eq 'adaptive-scopes').groups.requests.name | Should -Contain 'GetPurviewAdaptiveScope'
        ($registry.playwrightPlans | Where-Object id -eq 'adaptive-scopes').groups.requests.name | Should -Contain 'TestPurviewAdaptiveScopePermission'
        ($registry.playwrightPlans | Where-Object id -eq 'adaptive-scopes').groups.requests.name | Should -Not -Contain 'NewPurviewAdaptiveScope'
        ($registry.playwrightPlans | Where-Object id -eq 'adaptive-scopes').groups.requests.name | Should -Not -Contain 'RemovePurviewAdaptiveScope'
        ($registry.playwrightPlans | Where-Object id -eq 'administrative-units').groups.requests.name | Should -Contain 'GetPurviewAdministrativeUnit'
        ($registry.playwrightPlans | Where-Object id -eq 'administrative-units').groups.requests.name | Should -Contain 'TestPurviewAdministrativeUnitPermission'
        ($registry.playwrightPlans | Where-Object id -eq 'data-connectors').groups.requests.name | Should -Contain 'GetPurviewDataConnectorCatalog'
        ($registry.playwrightPlans | Where-Object id -eq 'data-connectors').groups.requests.name | Should -Contain 'GetPurviewDataConnectorTenantLicense'
        ($registry.playwrightPlans | Where-Object id -eq 'my-data-connectors').groups.requests.name | Should -Contain 'GetPurviewDataConnectorProvisioningInfo'
        ($registry.playwrightPlans | Where-Object id -eq 'my-data-connectors').groups.requests.name | Should -Contain 'GetPurviewDataConnectorLicenseStatus'
        ($registry.playwrightPlans | Where-Object id -eq 'my-data-connectors').groups.requests.name | Should -Contain 'GetPurviewDataConnectorJob'
        ($registry.playwrightPlans | Where-Object id -eq 'devices').groups.requests.name | Should -Contain 'GetPurviewDeviceFilter'
        ($registry.playwrightPlans | Where-Object id -eq 'devices').groups.requests.name | Should -Contain 'GetPurviewDevice'
        ($registry.playwrightPlans | Where-Object id -eq 'device-health').groups.requests.name | Should -Contain 'GetPurviewDeviceUpdatedCountLast1Day'
        ($registry.playwrightPlans | Where-Object id -eq 'device-health').groups.requests.name | Should -Contain 'GetPurviewDeviceCountLast30Day'
        ($registry.playwrightPlans | Where-Object id -eq 'device-packages').groups.requests.name | Should -Contain 'GetPurviewDeviceOnboardingPackage'
        ($registry.playwrightPlans | Where-Object id -eq 'device-packages').groups.requests.name | Should -Contain 'GetPurviewDeviceOffboardingPackage'
        ($registry.playwrightPlans | Where-Object id -eq 'optical-character-recognition').groups.requests.name | Should -Contain 'GetPurviewOcrConfiguration'
        ($registry.playwrightPlans | Where-Object id -eq 'endpoint-dlp-settings').groups.requests.name | Should -Contain 'GetDlpSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'device-diagnostics-settings').groups.requests.name | Should -Contain 'GetPurviewEndpointDlpOnDemandDiagnosticsSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'userbased-aggregation-settings').groups.requests.name | Should -Contain 'GetDlpAlertAggregationPolicyConfig'
        ($registry.playwrightPlans | Where-Object id -eq 'analytics-settings').groups.requests.name | Should -Contain 'SearchPurviewActivityExplorer'
        ($registry.playwrightPlans | Where-Object id -eq 'email-template-settings').groups.requests.name | Should -Contain 'GetPurviewDlpEmailTemplate'
        ($registry.playwrightPlans | Where-Object id -eq 'file-quarantine-settings').groups.requests.name | Should -Contain 'GetDlpFileQuarantinePolicyConfig'
        ($registry.playwrightPlans | Where-Object id -eq 'file-quarantine-settings').groups.requests.name | Should -Contain 'SearchFileQuarantineSites'
        ($registry.playwrightPlans | Where-Object id -eq 'power-automate-settings').groups.requests.name | Should -Contain 'GetPurviewDlpPowerAutomateWorkflow'
        ($registry.playwrightPlans | Where-Object id -eq 'jit-protection-settings').groups.requests.name | Should -Contain 'GetPurviewEndpointDlpJustInTimeProtection'
        ($registry.playwrightPlans | Where-Object id -eq 'information-barriers-overview').groups.requests.name | Should -Contain 'GetPurviewInformationBarrierAnalyticsSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'information-barriers-segments').groups.requests.name | Should -Contain 'GetPurviewInformationBarrierSegment'
        ($registry.playwrightPlans | Where-Object id -eq 'information-barriers-policies').groups.requests.name | Should -Contain 'GetPurviewInformationBarrierPolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'information-barriers-policy-applications').groups.requests.name | Should -Contain 'GetPurviewInformationBarrierPolicyApplicationStatus'
        ($registry.playwrightPlans | Where-Object id -eq 'information-protection-settings').groups.requests.name | Should -Contain 'GetSensitivityLabelPolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'information-protection-settings').groups.requests.name | Should -Contain 'GetDlpSetting'
        ($registry.playwrightPlans | Where-Object id -eq 'trainable-classifiers').groups.requests.name | Should -Contain 'GetTrainableClassifierMetadata'
        ($registry.playwrightPlans | Where-Object id -eq 'exchange-legacy-admin').groups.requests.name | Should -Contain 'GetExchangeRetentionPolicyAdminCommand'
        ($registry.playwrightPlans | Where-Object id -eq 'exchange-legacy-admin').groups.requests.name | Should -Contain 'GetTransportConfigAdminCommand'
        ($registry.playwrightPlans | Where-Object id -eq 'retention-labels').groups.requests.name | Should -Contain 'GetRetentionLabel'
        ($registry.playwrightPlans | Where-Object id -eq 'retention-policies').groups.requests.name | Should -Contain 'GetRetentionPolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'retention-label-policies').groups.requests.name | Should -Contain 'GetRetentionLabelPolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'retention-label-policies').groups.requests.name | Should -Contain 'GetAppRetentionPolicy'
        ($registry.playwrightPlans | Where-Object id -eq 'records-management-settings').groups.requests.name | Should -Contain 'GetRecordsManagementMetadataEditBlockingEnabled'
        ($registry.playwrightPlans | Where-Object id -eq 'account-settings').groups.requests.name | Should -Contain 'GetPurviewAccountDetail'
        ($registry.playwrightPlans | Where-Object id -eq 'account-settings').groups.requests.name | Should -Contain 'GetPurviewAccountPermission'
        ($registry.playwrightPlans | Where-Object id -eq 'data-catalog').groups.requests.name | Should -Contain 'GetPurviewCollectionPermission'
        ($registry.playwrightPlans | Where-Object id -eq 'data-catalog').groups.requests.name | Should -Contain 'GetPurviewCatalogTypeDefinition'
        ($registry.playwrightPlans | Where-Object id -eq 'data-catalog').groups.requests.name | Should -Contain 'GetPurviewCatalogOverview'
        ($registry.playwrightPlans | Where-Object id -eq 'data-catalog').groups.requests.name | Should -Contain 'SearchPurviewCatalog'
        ($registry.playwrightPlans | Where-Object id -eq 'data-shares').groups.requests.name | Should -Contain 'GetPurviewReceivedShare'
        ($registry.routes | Where-Object name -eq 'GetAuditEnabled').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetAuditLogSearch').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetProtectionAlert').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetSensitivityLabel').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetTrainableClassifierModel').family | Should -Be 'gws'
        ($registry.routes | Where-Object name -eq 'GetCommunicationCompliancePolicy').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetCommunicationComplianceNoticeTemplate').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetCommunicationComplianceServiceSetting').confidence | Should -Be 'medium'
        ($registry.routes | Where-Object name -eq 'GetCommunicationComplianceCrossPolicyRemediationSetting').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetCommunicationCompliancePolicyMatchPreservationSetting').confidence | Should -Be 'medium'
        ($registry.routes | Where-Object name -eq 'GetCommunicationCompliancePrivacySetting').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'TestCommunicationComplianceCapability').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'GetPurviewInsiderRiskTenantStatus').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewInsiderRiskMcasEnabled').family | Should -Be 'insiderrisk'
        ($registry.routes | Where-Object name -eq 'GetPurviewInsiderRiskIndicatorLimit').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewInsiderRiskCustomIndicator').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewInsiderRiskPolicyScoringDefault').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetRetentionLabel').confidence | Should -Be 'medium'
        ($registry.routes | Where-Object name -eq 'GetRetentionLabelPolicy').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetRetentionLabelPolicy').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetRetentionPolicy').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetAppRetentionPolicy').stable | Should -BeFalse
        ($registry.routes | Where-Object name -eq 'SearchPurviewActivityExplorer').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'SearchPurviewActivityExplorer').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewInformationBarrierAnalyticsSetting').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewInformationBarrierSegment').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewInformationBarrierPolicy').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewInformationBarrierPolicy').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewInformationBarrierPolicyApplicationStatus').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'InvokePurviewAdminCommand').family | Should -Be 'admin'
        ($registry.routes | Where-Object name -eq 'InvokePurviewAdminCommand').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'InvokePurviewAdminCommand').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewDlpEmailTemplate').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDlpEmailTemplate').confidence | Should -Be 'medium'
        ($registry.routes | Where-Object name -eq 'GetPurviewEndpointDlpJustInTimeProtection').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewEndpointDlpJustInTimeProtection').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewDlpPowerAutomateWorkflow').family | Should -Be 'msflow'
        ($registry.routes | Where-Object name -eq 'GetPurviewDlpPowerAutomateWorkflow').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewReceivedShare').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewReceivedShare').evidence | Should -Be 'portal-live-empty'
        ($registry.routes | Where-Object name -eq 'GetEDiscoveryRoleMapping').family | Should -Be 'aedmcc'
        ($registry.routes | Where-Object name -eq 'GetEDiscoveryCase').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewEntraRole').family | Should -Be 'm365'
        ($registry.routes | Where-Object name -eq 'GetPurviewEntraRole').surface | Should -Be 'Portal'
        ($registry.routes | Where-Object name -eq 'GetPurviewEntraRole').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewRoleGroupDefinition').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewRoleGroupDetail').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewRoleDefinition').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewRoleGroupAssignment').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'TestPurviewRoleGroupPermission').family | Should -Be 'gws'
        ($registry.routes | Where-Object name -eq 'GetPurviewAdaptiveScope').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewAdaptiveScope').confidence | Should -Be 'high'
        ($registry.routes | Where-Object name -eq 'GetPurviewAdministrativeUnit').family | Should -Be 'msgraph'
        ($registry.routes | Where-Object name -eq 'GetPurviewAdministrativeUnit').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewFileQuarantineSite').family | Should -Be 'msgraph'
        ($registry.routes | Where-Object name -eq 'GetPurviewFileQuarantineSite').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorCatalog').family | Should -Be 'ingestion'
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorCatalog').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorTenantLicense').family | Should -Be 'dgs'
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorTenantLicense').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorProvisioningInfo').family | Should -Be 'ingestion'
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorProvisioningInfo').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorLicenseStatus').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDataConnectorJob').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewDeviceUpdatedCountLast1Day').family | Should -Be 'mtp'
        ($registry.routes | Where-Object name -eq 'GetPurviewDeviceCountLast30Day').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'InvokePurviewAdminCommand').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'InvokePurviewAdminCommand').family | Should -Be 'admin'
        ($registry.routes | Where-Object name -eq 'GetPurviewAccountDetail').surface | Should -Be 'Service'
        ($registry.routes | Where-Object name -eq 'GetPurviewAccountFeature').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewCollectionPermission').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewCollectionPermission').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'GetPurviewCatalogTypeDefinition').family | Should -Be 'catalog'
        ($registry.routes | Where-Object name -eq 'GetPurviewCatalogTypeDefinition').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewCatalogOverview').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewCatalogOverview').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'SearchPurviewCatalog').method | Should -Be 'POST'
        ($registry.routes | Where-Object name -eq 'SearchPurviewCatalog').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetOverallProtectionStatus').family | Should -Be 'purviewplatform'
        ($registry.routes | Where-Object name -eq 'GetDlpAlertAgentPolicyInsight').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetInvestigation').family | Should -Be 'dsi'
        ($registry.routes | Where-Object name -eq 'GetInvestigation').confidence | Should -Be 'medium'
        ($registry.routes | Where-Object name -eq 'GetRecordsManagementAllowKeepLabelDeletionSharePoint').family | Should -Be 'spo'
        ($registry.routes | Where-Object name -eq 'GetAIBaselineSummary').family | Should -Be 'cpm'
        ($registry.routes | Where-Object name -eq 'GetPurviewForAISetting').path | Should -Be '/di/find/PurviewForAISetting?tenantid={EncodedTenantId}'
        ($registry.routes | Where-Object name -eq 'GetPurviewForAIComplianceRecommendation').stable | Should -BeTrue
        ($registry.routes | Where-Object name -eq 'GetPurviewForAIComplianceRecommendation').family | Should -Be 'di'
        ($registry.discoveryRoutes | Where-Object name -eq 'AuditSearch').planIds | Should -Contain 'audit-search'
        ($registry.discoveryRoutes | Where-Object name -eq 'ComplianceAlerts').planIds | Should -Contain 'compliance-alerts'
        ($registry.discoveryRoutes | Where-Object name -eq 'HomeInsights').planIds | Should -Contain 'home-insights'
        ($registry.discoveryRoutes | Where-Object name -eq 'DsiOverview').planIds | Should -Contain 'dsi-overview'
        ($registry.discoveryRoutes | Where-Object name -eq 'UsageCenterPremium').planIds | Should -Contain 'usage-center-premium'
        ($registry.discoveryRoutes | Where-Object name -eq 'CommunicationComplianceSettings').planIds | Should -Contain 'communication-compliance-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'InsiderRiskSettings').planIds | Should -Contain 'insider-risk-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'EDiscoverySettings').planIds | Should -Contain 'ediscovery-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'PurviewEntraRoles').planIds | Should -Contain 'purview-entra-roles'
        ($registry.discoveryRoutes | Where-Object name -eq 'PurviewPermissions').planIds | Should -Contain 'purview-permissions'
        ($registry.discoveryRoutes | Where-Object name -eq 'AdaptiveScopes').planIds | Should -Contain 'adaptive-scopes'
        ($registry.discoveryRoutes | Where-Object name -eq 'AdministrativeUnits').planIds | Should -Contain 'administrative-units'
        ($registry.discoveryRoutes | Where-Object name -eq 'DataConnectors').planIds | Should -Contain 'data-connectors'
        ($registry.discoveryRoutes | Where-Object name -eq 'MyDataConnectors').planIds | Should -Contain 'my-data-connectors'
        ($registry.discoveryRoutes | Where-Object name -eq 'Devices').planIds | Should -Contain 'devices'
        ($registry.discoveryRoutes | Where-Object name -eq 'DeviceHealth').planIds | Should -Contain 'device-health'
        ($registry.discoveryRoutes | Where-Object name -eq 'DevicePackages').planIds | Should -Contain 'device-packages'
        ($registry.discoveryRoutes | Where-Object name -eq 'DeviceDiagnosticsSettings').planIds | Should -Contain 'device-diagnostics-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'UserbasedAggregation').planIds | Should -Contain 'userbased-aggregation-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'FileQuarantine').planIds | Should -Contain 'file-quarantine-settings'
        ($registry.discoveryRoutes | Where-Object name -eq 'OcrSettings').planIds | Should -Contain 'optical-character-recognition'
        ($registry.discoveryRoutes | Where-Object name -eq 'ExchangeLegacyAdmin').workload | Should -Be 'ExchangeLegacy'
        ($registry.discoveryRoutes | Where-Object name -eq 'AccountSettings').surface | Should -Be 'Service'
        ($registry.discoveryRoutes | Where-Object name -eq 'DataCatalog').planIds | Should -Contain 'data-catalog'
        (($registry.playwrightPlans | Where-Object id -eq 'ai-settings').groups.requests.name) | Should -Contain 'GetPurviewForAIComplianceRecommendation'
        (($registry.playwrightPlans | Where-Object id -eq 'ai-settings').groups.requests.name) | Should -Contain 'GetPurviewForAIDataLeakRecommendation'
    }
}
