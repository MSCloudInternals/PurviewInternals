Describe 'PurviewInternals module' {
    It 'exports the expected public functions' {
        $expectedFunctions = @(
            'Add-PurviewEDiscoveryCaseAdmin',
            'Add-PurviewRoleGroupMember',
            'Close-PurviewComplianceCase',
            'Connect-PurviewPortal',
            'Connect-PurviewPortalByBrowser',
            'Connect-PurviewPortalBySSO',
            'Disconnect-PurviewPortal',
            'Get-PurviewAIBaselineSummary',
            'Get-PurviewAccount',
            'Get-PurviewAccountFeature',
            'Get-PurviewAccountPermission',
            'Get-PurviewAccessToken',
            'Get-PurviewAdaptiveScope',
            'Get-PurviewAiDefaultWorkspace',
            'Get-PurviewAIHubActionStatus',
            'Get-PurviewAiOversharingAssessment',
            'Get-PurviewAIRecommendation',
            'Get-PurviewAdministrativeUnit',
            'Get-PurviewAdminAuditLogConfig',
            'Get-PurviewAlertPolicy',
            'Get-PurviewAuditEventAggregate',
            'Get-PurviewAuditLogRetentionPolicy',
            'Get-PurviewAuditOverview',
            'Get-PurviewAuditSearchEvent',
            'Get-PurviewAuditSearchJob',
            'Get-PurviewAuditSearchResult',
            'Get-PurviewAuditSearchSummary',
            'Get-PurviewAppRetentionPolicy',
            'Get-PurviewAuditStatus',
            'Get-PurviewAutoSensitivityLabelPolicy',
            'Get-PurviewAutoSensitivityLabelRule',
            'Get-PurviewBillingAccount',
            'Get-PurviewBillingConfiguration',
            'Get-PurviewCachedRole',
            'Get-PurviewCatalogOverview',
            'Get-PurviewCatalogTypeDefinition',
            'Get-PurviewClassificationType',
            'Get-PurviewCollectionPermission',
            'Get-PurviewCommunicationComplianceOverview',
            'Get-PurviewCommunicationComplianceNoticeTemplate',
            'Get-PurviewCommunicationCompliancePolicy',
            'Get-PurviewCommunicationComplianceServiceSetting',
            'Get-PurviewCommunicationComplianceSetting',
            'Get-PurviewCaseHoldRule',
            'Get-PurviewTransportJournalingConfig',
            'Get-PurviewTransportRule',
            'New-PurviewTransportRule',
            'Set-PurviewTransportRule',
            'Enable-PurviewTransportRule',
            'Disable-PurviewTransportRule',
            'Remove-PurviewTransportRule',
            'Get-PurviewOrganizationConfig',
            'Get-PurviewAcceptedDomain',
            'New-PurviewAcceptedDomain',
            'Set-PurviewAcceptedDomain',
            'Remove-PurviewAcceptedDomain',
            'Get-PurviewRemoteDomain',
            'New-PurviewRemoteDomain',
            'Set-PurviewRemoteDomain',
            'Remove-PurviewRemoteDomain',
            'Get-PurviewInboundConnector',
            'New-PurviewInboundConnector',
            'Set-PurviewInboundConnector',
            'Remove-PurviewInboundConnector',
            'Get-PurviewOutboundConnector',
            'New-PurviewOutboundConnector',
            'Set-PurviewOutboundConnector',
            'Remove-PurviewOutboundConnector',
            'Get-PurviewComplianceCase',
            'Get-PurviewDlpKeywordDictionary',
            'Get-PurviewAppRetentionRule',
            'Get-PurviewHoldCompliancePolicy',
            'Get-PurviewSupervisoryReviewPolicy',
            'Get-PurviewSupervisoryReviewRule',
            'Get-PurviewRetentionTagStorage',
            'Get-PurviewEDiscoveryCaseAdmin',
            'Get-PurviewManagementRoleAssignment',
            'Get-PurviewManagementRole',
            'Get-PurviewComplianceManagerAssessment',
            'Get-PurviewComplianceManagerAutomation',
            'Get-PurviewComplianceManagerImprovementAction',
            'Get-PurviewComplianceManagerOverview',
            'Get-PurviewComplianceManagerPremiumRegulationSummary',
            'Get-PurviewComplianceManagerRegulationTemplate',
            'Get-PurviewComplianceManagerTenantFilter',
            'Get-PurviewComplianceManagerUserProfile',
            'Get-PurviewComplianceSearch',
            'Get-PurviewComplianceSearchAction',
            'Get-PurviewConnection',
            'Get-PurviewCopilotDataShareSetting',
            'Get-PurviewConditionalAccessPolicy',
            'Get-PurviewCustomTag',
            'Get-PurviewDataConnector',
            'Get-PurviewDataConnectorStatus',
            'Get-PurviewDataExplorerAggregate',
            'Get-PurviewDataExplorerLocation',
            'Get-PurviewDataSecurityOverview',
            'Get-PurviewDevice',
            'Get-PurviewDeviceFilter',
            'Get-PurviewDeviceConfigurationPolicy',
            'Get-PurviewDeviceHealth',
            'Get-PurviewDevicePackage',
            'Get-PurviewDlpSensitiveInformationTypeRulePackage',
            'Get-PurviewReceivedShare',
            'Get-PurviewDeviceTenantPolicy',
            'Get-PurviewDirectoryRole',
            'Get-PurviewDispositionStatistic',
            'Get-PurviewDlpAlertAggregationSetting',
            'Get-PurviewDlpEmailTemplate',
            'Get-PurviewDlpPowerAutomateWorkflow',
            'Get-PurviewDlpAlertInsight',
            'Get-PurviewDlpCompliancePolicy',
            'Get-PurviewDlpComplianceRule',
            'Get-PurviewDlpPolicyMap',
            'Get-PurviewDlpEdmSchema',
            'Get-PurviewDlpFileQuarantineSetting',
            'Get-PurviewFilePlanPropertyAuthority',
            'Get-PurviewFilePlanPropertyCategory',
            'Get-PurviewFilePlanPropertyCitation',
            'Get-PurviewFilePlanPropertyDepartment',
            'Get-PurviewFilePlanPropertyReferenceId',
            'Get-PurviewFilePlanPropertySubCategory',
            'Get-PurviewFileQuarantineSite',
            'Get-PurviewEndpointDlpApplicationGroup',
            'Get-PurviewEndpointDlpAdvancedClassificationSetting',
            'Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting',
            'Get-PurviewEndpointDlpAuditFileActivitySetting',
            'Get-PurviewEndpointDlpBusinessJustificationSetting',
            'Get-PurviewEndpointDlpCloudServiceDomain',
            'Get-PurviewEndpointDlpDefaultPathExclusionSetting',
            'Get-PurviewEndpointDlpEvidenceCollectionSetting',
            'Get-PurviewEndpointDlpFileExtensionGroup',
            'Get-PurviewEndpointDlpJustInTimeProtectionSetting',
            'Get-PurviewEndpointDlpLogCollectionSetting',
            'Get-PurviewEndpointDlpMachineCount',
            'Get-PurviewEndpointDlpMachineStatusHistory',
            'Get-PurviewEndpointDlpNetworkShareCoverageSetting',
            'Get-PurviewEndpointDlpNetworkShareGroup',
            'Get-PurviewEndpointDlpOnDemandDiagnosticsSetting',
            'Get-PurviewEndpointDlpOnboardedServerSetting',
            'Get-PurviewEndpointDlpPathExclusion',
            'Get-PurviewEndpointDlpPrinterGroup',
            'Get-PurviewEndpointDlpSetting',
            'Get-PurviewEndpointDlpUnallowedApplication',
            'Get-PurviewEndpointDlpUnallowedBrowser',
            'Get-PurviewDlpSetting',
            'Get-PurviewDlpSensitiveInformationType',
            'Get-PurviewDiscoveryRoute',
            'Get-PurviewEntraRole',
            'Get-PurviewEDiscoveryCase',
            'Get-PurviewEDiscoveryRoleMapping',
            'Get-PurviewExchangeRetentionPolicy',
            'Get-PurviewExchangeRetentionTag',
            'Get-PurviewForAISetting',
            'Disable-PurviewInformationBarrierPolicy',
            'Get-PurviewGetStartedTask',
            'Get-PurviewInformationBarrierAnalyticsSetting',
            'Get-PurviewInformationBarrierPolicyApplication',
            'Get-PurviewInformationBarrierPolicy',
            'Get-PurviewInformationBarrierSegment',
            'Get-PurviewInformationProtectionTenantInfo',
            'Get-PurviewInsiderRiskActivityAggregate',
            'Get-PurviewInsiderRiskAgentRiskAggregate',
            'Get-PurviewInsiderRiskCloudAppStatus',
            'Get-PurviewInsiderRiskCustomIndicator',
            'Get-PurviewInsiderRiskIndicatorLimit',
            'Get-PurviewInsiderRiskIndicatorProfile',
            'Get-PurviewInsiderRiskIndicatorProfileCount',
            'Get-PurviewInsiderRiskOnboardingChecklist',
            'Get-PurviewInsiderRiskPolicy',
            'Get-PurviewInsiderRiskPolicyMetric',
            'Get-PurviewInsiderRiskPolicyScoringDefault',
            'Get-PurviewInsiderRiskSetting',
            'Get-PurviewInsiderRiskTag',
            'Get-PurviewInsiderRiskTenantStatus',
            'Get-PurviewInvestigation',
            'Get-PurviewJournalRule',
            'Disable-PurviewJournalRule',
            'Enable-PurviewJournalRule',
            'Get-PurviewRetentionEvent',
            'Get-PurviewRetentionLabel',
            'Get-PurviewRetentionLabelPolicy',
            'Get-PurviewRetentionPolicy',
            'Get-PurviewRetentionRule',
            'New-PurviewAdaptiveScope',
            'New-PurviewAlertPolicy',
            'New-PurviewAuditLogRetentionPolicy',
            'New-PurviewAutoSensitivityLabelPolicy',
            'New-PurviewAutoSensitivityLabelRule',
            'New-PurviewComplianceCase',
            'New-PurviewDlpKeywordDictionary',
            'New-PurviewAppRetentionPolicy',
            'New-PurviewAppRetentionRule',
            'New-PurviewCaseHoldRule',
            'New-PurviewDeviceConfigurationPolicy',
            'New-PurviewDeviceTenantPolicy',
            'New-PurviewManagementRole',
            'New-PurviewManagementRoleAssignment',
            'New-PurviewExchangeRetentionPolicy',
            'New-PurviewExchangeRetentionTag',
            'New-PurviewSupervisoryReviewPolicy',
            'New-PurviewSupervisoryReviewRule',
            'New-PurviewJournalRule',
            'New-PurviewHoldCompliancePolicy',
            'New-PurviewComplianceSearch',
            'New-PurviewComplianceSearchAction',
            'New-PurviewDlpComplianceRule',
            'New-PurviewDlpCompliancePolicy',
            'New-PurviewFilePlanPropertyAuthority',
            'New-PurviewFilePlanPropertyCategory',
            'New-PurviewFilePlanPropertyCitation',
            'New-PurviewFilePlanPropertyDepartment',
            'New-PurviewFilePlanPropertyReferenceId',
            'New-PurviewFilePlanPropertySubCategory',
            'New-PurviewInformationBarrierPolicy',
            'New-PurviewInformationBarrierSegment',
            'New-PurviewRetentionLabel',
            'New-PurviewRetentionPolicy',
            'New-PurviewRetentionRule',
            'New-PurviewRoleGroup',
            'New-PurviewSensitivityLabel',
            'New-PurviewSensitivityLabelPolicy',
            'Get-PurviewMcasAppConnector',
            'Get-PurviewMipSavedQuery',
            'Get-PurviewNodocSpecCandidate',
            'Get-PurviewOcrSetting',
            'Get-PurviewPremiumUsage',
            'Get-PurviewProtectionCompliancePolicy',
            'Get-PurviewRecommendedTask',
            'Get-PurviewRecordsManagementSetting',
            'Get-PurviewRemovableMediaGroup',
            'Remove-PurviewAdaptiveScope',
            'Remove-PurviewAlertPolicy',
            'Remove-PurviewAuditLogRetentionPolicy',
            'Remove-PurviewAutoSensitivityLabelPolicy',
            'Remove-PurviewAutoSensitivityLabelRule',
            'Remove-PurviewComplianceCase',
            'Remove-PurviewDlpKeywordDictionary',
            'Remove-PurviewAppRetentionPolicy',
            'Remove-PurviewAppRetentionRule',
            'Remove-PurviewCaseHoldRule',
            'Remove-PurviewDeviceConfigurationPolicy',
            'Remove-PurviewDeviceTenantPolicy',
            'Remove-PurviewEDiscoveryCaseAdmin',
            'Remove-PurviewManagementRole',
            'Remove-PurviewManagementRoleAssignment',
            'Remove-PurviewExchangeRetentionPolicy',
            'Remove-PurviewExchangeRetentionTag',
            'Remove-PurviewSupervisoryReviewPolicy',
            'Remove-PurviewSupervisoryReviewRule',
            'Remove-PurviewJournalRule',
            'Remove-PurviewHoldCompliancePolicy',
            'Remove-PurviewComplianceSearch',
            'Remove-PurviewComplianceSearchAction',
            'Remove-PurviewDlpComplianceRule',
            'Remove-PurviewDlpCompliancePolicy',
            'Remove-PurviewEndpointDlpApplicationGroup',
            'Remove-PurviewEndpointDlpCloudServiceDomain',
            'Remove-PurviewEndpointDlpFileExtensionGroup',
            'Remove-PurviewInformationBarrierPolicy',
            'Remove-PurviewInformationBarrierSegment',
            'Remove-PurviewEndpointDlpJustInTimeProtectionSetting',
            'Remove-PurviewEndpointDlpPathExclusion',
            'Remove-PurviewEndpointDlpPrinterGroup',
            'Remove-PurviewEndpointDlpUnallowedApplication',
            'Remove-PurviewEndpointDlpUnallowedBrowser',
            'Remove-PurviewFilePlanPropertyAuthority',
            'Remove-PurviewFilePlanPropertyCategory',
            'Remove-PurviewFilePlanPropertyCitation',
            'Remove-PurviewFilePlanPropertyDepartment',
            'Remove-PurviewFilePlanPropertyReferenceId',
            'Remove-PurviewFilePlanPropertySubCategory',
            'Remove-PurviewRemovableMediaGroup',
            'Remove-PurviewRetentionLabel',
            'Remove-PurviewRetentionPolicy',
            'Remove-PurviewRetentionRule',
            'Remove-PurviewRoleGroup',
            'Remove-PurviewRoleGroupMember',
            'Remove-PurviewSensitivityLabel',
            'Remove-PurviewSensitivityLabelPolicy',
            'Get-PurviewRoleDefinition',
            'Get-PurviewRoleAssignmentPolicy',
            'Get-PurviewRoleGroup',
            'Get-PurviewRoleGroupMember',
            'Get-PurviewSensitivityLabel',
            'Get-PurviewSensitivityLabelPolicy',
            'Get-PurviewServiceAnnouncementMessage',
            'Get-PurviewSharePointAipSetting',
            'Get-PurviewSpaAuthCode',
            'Get-PurviewSubscribedSku',
            'Get-PurviewTenantContext',
            'Get-PurviewTrainableClassifier',
            'Invoke-PurviewRestMethod',
            'Search-PurviewActivityExplorer',
            'Search-PurviewCatalog',
            'Set-PurviewAdaptiveScope',
            'Set-PurviewAlertPolicy',
            'Set-PurviewAuditLogRetentionPolicy',
            'Set-PurviewAutoSensitivityLabelPolicy',
            'Set-PurviewAutoSensitivityLabelRule',
            'Set-PurviewComplianceCase',
            'Set-PurviewDlpKeywordDictionary',
            'Set-PurviewAppRetentionPolicy',
            'Set-PurviewAppRetentionRule',
            'Set-PurviewCaseHoldRule',
            'Set-PurviewDeviceConfigurationPolicy',
            'Set-PurviewDeviceTenantPolicy',
            'Set-PurviewExchangeRetentionPolicy',
            'Set-PurviewExchangeRetentionTag',
            'Set-PurviewSupervisoryReviewPolicy',
            'Set-PurviewSupervisoryReviewRule',
            'Set-PurviewJournalRule',
            'Set-PurviewHoldCompliancePolicy',
            'Set-PurviewComplianceSearch',
            'Set-PurviewConnectionSettings',
            'Set-PurviewDlpComplianceRule',
            'Set-PurviewDlpCompliancePolicy',
            'Set-PurviewDlpAlertAggregationSetting',
            'Set-PurviewDlpFileQuarantineSetting',
            'Set-PurviewEndpointDlpApplicationGroup',
            'Set-PurviewEndpointDlpAdvancedClassificationSetting',
            'Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting',
            'Set-PurviewEndpointDlpAuditFileActivitySetting',
            'Set-PurviewEndpointDlpBusinessJustificationSetting',
            'Set-PurviewEndpointDlpCloudServiceDomain',
            'Set-PurviewEndpointDlpDefaultPathExclusionSetting',
            'Set-PurviewEndpointDlpEvidenceCollectionSetting',
            'Set-PurviewEndpointDlpFileExtensionGroup',
            'Set-PurviewEndpointDlpJustInTimeProtectionSetting',
            'Set-PurviewEndpointDlpNetworkShareCoverageSetting',
            'Set-PurviewEndpointDlpOnDemandDiagnosticsSetting',
            'Set-PurviewEndpointDlpOnboardedServerSetting',
            'Set-PurviewEndpointDlpPathExclusion',
            'Set-PurviewEndpointDlpPrinterGroup',
            'Set-PurviewEndpointDlpUnallowedApplication',
            'Set-PurviewEndpointDlpUnallowedBrowser',
            'Set-PurviewInformationBarrierPolicy',
            'Set-PurviewInformationBarrierSegment',
            'Set-PurviewRemovableMediaGroup',
            'Set-PurviewRetentionLabel',
            'Set-PurviewRetentionPolicy',
            'Set-PurviewRetentionRule',
            'Set-PurviewRoleGroup',
            'Set-PurviewSensitivityLabel',
            'Set-PurviewSensitivityLabelPolicy',
            'Start-PurviewComplianceSearch',
            'Start-PurviewInformationBarrierPolicyApplication',
            'Stop-PurviewComplianceSearch',
            'Test-PurviewAdaptiveScopePermission',
            'Test-PurviewAdministrativeUnitPermission',
            'Test-PurviewCommunicationComplianceCapability',
            'Set-PurviewManagementRoleAssignment',
            'Set-PurviewOrganizationConfig',
            'Set-PurviewTransportJournalingConfig',
            'New-PurviewDlpSensitiveInformationTypeRulePackage',
            'New-PurviewRetentionEvent',
            'New-PurviewRoleAssignmentPolicy',
            'Remove-PurviewDlpSensitiveInformationTypeRulePackage',
            'Remove-PurviewRetentionEvent',
            'Remove-PurviewRoleAssignmentPolicy',
            'Set-PurviewAdminAuditLogConfig',
            'Set-PurviewDlpSensitiveInformationTypeRulePackage',
            'Set-PurviewRoleAssignmentPolicy',
            'Test-PurviewRoleGroupPermission',
            'Update-PurviewConnectionSettings',
            'Update-PurviewEDiscoveryCaseAdmin',
            'Update-PurviewRoleGroupMember'
        )

        $module = Get-Module PurviewInternals
        $module.ExportedFunctions.Keys | Sort-Object | Should -Be ($expectedFunctions | Sort-Object)
    }

    It 'loads the stable discovery routes from the registry artifact' {
        $routes = Get-PurviewDiscoveryRoute -StableOnly
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/api/v2/auth/GetCachedRoles').confidence | Should -Be 'high'
    }

    It 'promotes live-captured DLP routes to stable while leaving speculative DI routes in preview' {
        $routes = Get-PurviewDiscoveryRoute -Family 'di'
        $allRoutes = Get-PurviewDiscoveryRoute
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/di/find/DlpCompliancePolicy').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/PolicyConfig').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/JitConfiguration?tenantId={EncodedTenantId}').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/MipAnalyticsTenantSettings?tenantid={EncodedTenantId}').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/OrganizationSegment?tenantId={EncodedTenantId}').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/InformationBarrierPolicy?tenantId={EncodedTenantId}').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/ProtectionAlert').stable | Should -BeTrue
        ($allRoutes | Where-Object path -eq '/admin/beta/{TenantId}/InvokeCommand/').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/Label?filter=SkipValidation%20eq%20%27true%27').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/ComplianceTag').confidence | Should -Be 'medium'
        ($routes | Where-Object path -eq '/di/find/RetentionCompliancePolicy?filter=RetentionRuleTypes%20eq%20True').stable | Should -BeTrue
        ($allRoutes | Where-Object path -eq '/api/gateway/collections/actions/me' | Where-Object name -eq 'GetPurviewCollectionPermission').stable | Should -BeTrue
        ($allRoutes | Where-Object path -eq '/catalog/api/search/query?api-version=2023-02-01-preview' | Where-Object name -eq 'GetPurviewCatalogOverview').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/AppRetentionCompliancePolicy').stable | Should -BeFalse
        ($routes | Where-Object path -eq '/di/find/PurviewForAISetting?tenantid={EncodedTenantId}').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/di/find/PurviewForAI?tenantid={EncodedTenantId}&filter={EncodedPurviewForAIComplianceFilter}&startTime={EncodedRecommendationStartTime}&endTime={EncodedRecommendationEndTime}').stable | Should -BeTrue
        ($allRoutes | Where-Object path -eq "/msflow/environments/~default/flows?`$filter=properties/definitionSummary/triggers/any(t:%20t/api/name%20eq%20'shared_microsoft365compliance'%20and%20t/operationId%20eq%20'OnDlpRuleMatch')&`$top=50").stable | Should -BeTrue
    }

    It 'promotes the AI baseline route alongside the live-captured Compliance Manager routes' {
        $routes = Get-PurviewDiscoveryRoute -Family 'cpm'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/cpm/v1.0/Tenant/CompliancePostureSummary').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/cpm/v1.0/Tenant/AIBaselineSummary').stable | Should -BeTrue
    }

    It 'promotes the home insight routes to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'purviewplatform'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/purviewplatform/api/v1/insight/GetOverallProtectionStatus').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/purviewplatform/api/v1/insight/GetTypeAggregates?type=ScanStatus').confidence | Should -Be 'high'
        ($routes | Where-Object path -eq '/purviewplatform/api/v1/insight/GetTypeAggregatesByWorkload?type=SensitiveInformationType').stable | Should -BeTrue
    }

    It 'promotes the DSI investigation route to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'dsi'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/dsi/api/v1/investigations').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/dsi/api/v1/investigations').confidence | Should -Be 'medium'
    }

    It 'promotes the records management SharePoint policy routes to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'spo'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/spo/default/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetAdvancedRecordVersioningDisabled/').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/spo/default/_api/SP.CompliancePolicy.SPPolicyStoreProxy.GetMetadataEditBlockingEnabled/').confidence | Should -Be 'high'
    }

    It 'promotes the trainable classifier GWS routes to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'gws'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/gws/ipmlservice/CategoryTrainingModel/ModelMetadata?type=GlobalOOB%2CCustomizedOOB%2CCategoryModel').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/ipmlservice/CategoryTrainingModel/getAll').method | Should -Be 'POST'
        ($routes | Where-Object path -eq '/gws/CommsComplianceService/api/v1/Supervision/CommunicationTemplate?$top=50').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/CommsComplianceService/api/v1/Supervision/Policy?$top=25').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/CommsComplianceService/api/v1/Supervision/ServiceSettings').confidence | Should -Be 'medium'
        ($routes | Where-Object path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('CrossPolicyRemediation')").stable | Should -BeTrue
        ($routes | Where-Object path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('Privacy')").stable | Should -BeTrue
        ($routes | Where-Object path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('PolicyMatchPreservation')").confidence | Should -Be 'medium'
        ($routes | Where-Object path -eq '/gws/CommsComplianceService/api/v1/Supervision/CBAC/').method | Should -Be 'POST'
        ($routes | Where-Object path -eq '/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinitions').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinition').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/ComplianceAuthServer/v1.0/GetRBACRoleDefinitions').method | Should -Be 'POST'
        ($routes | Where-Object path -eq '/gws/ComplianceAuthServer/v1.0/GetPermissionsByRoleIdentifier').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes').confidence | Should -Be 'high'
    }

    It 'promotes the Data Catalog type-definition route to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'catalog'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03').surface | Should -Be 'Service'
        ($routes | Where-Object path -eq '/catalog/api/search/query?api-version=2023-02-01-preview&includeTermHierarchy=false').stable | Should -BeTrue
    }

    It 'promotes the eDiscovery routes from authenticated settings-page fetches to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'aedmcc'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/aedmcc/ediscovery/v1/getEDiscoveryRolesMapping').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/aedmcc/ediscovery/v1/purviewcases').confidence | Should -Be 'medium'
    }

    It 'promotes the Microsoft Entra role route while keeping app retention preview-only' {
        ($routes = Get-PurviewDiscoveryRoute -Family 'm365') | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/api/m365/platform/permissions/GetAll').stable | Should -BeTrue
        (($routes | Where-Object path -eq '/api/m365/platform/permissions/GetAll').surface | Select-Object -Unique) | Should -Be 'Portal'

        $diRoutes = Get-PurviewDiscoveryRoute -Family 'di'
        ($diRoutes | Where-Object path -eq '/di/find/AppRetentionCompliancePolicy').stable | Should -BeFalse
        ($diRoutes | Where-Object path -eq '/di/find/AppRetentionCompliancePolicy').confidence | Should -Be 'low'
    }

    It 'promotes the live-backed data connector routes to stable' {
        ($ingestionRoutes = Get-PurviewDiscoveryRoute -Family 'ingestion') | Should -Not -BeNullOrEmpty
        ($ingestionRoutes | Where-Object path -eq '/Ingestion/NativeConnectorSetup/NativeConnectorsInfo').stable | Should -BeTrue
        ($ingestionRoutes | Where-Object path -eq '/Ingestion/ConnectorProvisioningInfo').stable | Should -BeTrue
        ($ingestionRoutes | Where-Object path -eq '/Ingestion/NativeConnectorJob/hasValidLicense').stable | Should -BeTrue
        ($ingestionRoutes | Where-Object path -eq '/Ingestion/NativeConnectorJob').stable | Should -BeTrue

        ($dgsRoutes = Get-PurviewDiscoveryRoute -Family 'dgs') | Should -Not -BeNullOrEmpty
        ($dgsRoutes | Where-Object path -eq '/dgs/Item/GetTenantLicense').stable | Should -BeTrue
    }

    It 'promotes the live-backed device routes to stable' {
        ($routes = Get-PurviewDiscoveryRoute -Family 'mtp') | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/mtp/ndr/dlpmachines/filters').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/mtp/ndr/dlpmachines').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/mtp/ndr/dlpmachines/count?lookingBackInDays=30').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/mtp/ndr/dlpmachines/count?lookingBackInDays=1&configurationStatus=Updated').stable | Should -BeTrue
    }

    It 'promotes the live-backed device package routes to stable' {
        ($routes = Get-PurviewDiscoveryRoute -Family 'WdatpPublicApi') | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/WdatpPublicApi/dlp/onboard/sasuri?packageType=0&mgmtTool=4').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/WdatpPublicApi/dlp/onboard/sasuri?packageType=1&mgmtTool=4').stable | Should -BeTrue
    }

    It 'promotes the live-backed OCR route to stable' {
        ($routes = Get-PurviewDiscoveryRoute -Family 'di') | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/di/find/OcrConfiguration').stable | Should -BeTrue
    }

    It 'promotes the live-backed Insider Risk settings routes to stable' {
        ($diRoutes = Get-PurviewDiscoveryRoute -Family 'di') | Should -Not -BeNullOrEmpty
        ($diRoutes | Where-Object path -eq '/di/find/InsiderRiskPolicy?PageSize=200&filter=SkipPolicyHealth%20eq%20true').stable | Should -BeTrue

        ($insiderRiskRoutes = Get-PurviewDiscoveryRoute -Family 'insiderrisk') | Should -Not -BeNullOrEmpty
        ($insiderRiskRoutes | Where-Object path -eq '/insiderrisk/insiderrisk/api/v1.0/{TenantId}/IsMcasEnabled').stable | Should -BeTrue
        ($insiderRiskRoutes | Where-Object path -eq '/insiderrisk/insiderrisk/api/v1.0/{TenantId}/ExtensibleIndicators/limits').confidence | Should -Be 'high'
        ($insiderRiskRoutes | Where-Object path -eq '/insiderrisk/insiderrisk/api/v1.0/{TenantId}/ExtensibleIndicators?$filter=(inputConfig%2FType%20eq%20%27UserDefinedDetection%27)&$top=200&includeDeleted=false&pageSize=200&type=UserDefinedDetection').stable | Should -BeTrue
        ($insiderRiskRoutes | Where-Object path -eq '/insiderrisk/insiderrisk/api/v1.0/{TenantId}/PolicyScoringDefaults').stable | Should -BeTrue

        ($mdatpRoutes = Get-PurviewDiscoveryRoute -Family 'WdatpPublicApi') | Should -Not -BeNullOrEmpty
        ($mdatpRoutes | Where-Object path -eq '/WdatpPublicApi/irm/tenant/status').stable | Should -BeTrue
    }

    It 'promotes the administrative unit routes from authenticated settings-page fetches to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'msgraph'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/msgraph/v1.0/directory/administrativeUnits').stable | Should -BeTrue
        ($routes | Where-Object path -eq '/msgraph/v1.0/directory/administrativeUnits').confidence | Should -Be 'high'
    }

    It 'promotes the audit search routes from the authenticated audit shell to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'adtsch'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/adtsch/AuditEnabled').confidence | Should -Be 'high'
        $auditRoute = $routes | Where-Object path -eq '/adtsch/AuditLogSearch?pageSize={PageSize}'
        $auditRoute.stable | Should -BeTrue
        $auditRoute.confidence | Should -Be 'medium'
        $auditRoute.defaultPlaceholderValues.PageSize | Should -Be 150
    }

    It 'promotes the compliance alerts policy route from the authenticated alerts shell to stable' {
        $routes = Get-PurviewDiscoveryRoute -Family 'di'
        $routes | Should -Not -BeNullOrEmpty
        ($routes | Where-Object path -eq '/di/find/ProtectionAlert').confidence | Should -Be 'high'
    }
}

Describe 'Public command examples' {
    It 'documents every exported function and includes a preview for every ShouldProcess command' {
        $missing = foreach ($command in (Get-Module PurviewInternals).ExportedFunctions.Values) {
            $help = $command.ScriptBlock.Ast.GetHelpContent()
            if ([string]::IsNullOrWhiteSpace($help.Synopsis) -or -not $help.Examples.Count) {
                "$($command.Name) needs a synopsis and an example"
                continue
            }
            $calls = foreach ($example in $help.Examples) {
                $parseErrors = $null
                $ast = [Management.Automation.Language.Parser]::ParseInput($example, [ref]$null, [ref]$parseErrors)
                if ($parseErrors) { throw "$($command.Name) has invalid example syntax: $($parseErrors[0].Message)" }
                $ast.FindAll({
                    param($node)
                    $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq $command.Name
                }, $true)
            }
            if (-not $calls) { "$($command.Name) needs an example using the exported name" }
            $parameters = foreach ($call in $calls) {
                foreach ($element in $call.CommandElements) {
                    if ($element -is [Management.Automation.Language.CommandParameterAst]) {
                        $element.ParameterName
                    }
                }
            }
            foreach ($name in $parameters) {
                if (-not $command.Parameters.ContainsKey($name)) { "$($command.Name) has no parameter named $name" }
            }
            if ($command.Parameters.ContainsKey('WhatIf') -and 'WhatIf' -notin $parameters) {
                "$($command.Name) needs a WhatIf preview"
            }
        }
        $missing | Should -BeNullOrEmpty
    }
}
