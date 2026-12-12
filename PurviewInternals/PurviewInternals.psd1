@{

    RootModule        = 'PurviewInternals.psm1'

    ModuleVersion     = '0.0.1'

    GUID              = '8c262f7d-75cb-48d4-8869-f8fc1d4313fc'

    Author            = 'Nathan McNulty'

    CompanyName       = 'Community Contributors'

    Copyright         = '(c) Nathan McNulty. All rights reserved.'

    Description       = 'The unofficial PowerShell module for interacting with the Microsoft Purview portal.'

    PowerShellVersion = '7.6'

    FormatsToProcess  = @('PurviewInternals.Format.ps1xml')
    FunctionsToExport = @(
        'Connect-PurviewPortal',
        'Connect-PurviewPortalByBrowser',
        'Disconnect-PurviewPortal',
        'Get-PurviewAIBaselineSummary',
        'Get-PurviewAIRecommendation',
        'Get-PurviewAccount',
        'Get-PurviewAccountFeature',
        'Get-PurviewAccountPermission',
        'Get-PurviewAccessToken',
        'Get-PurviewAdaptiveScope',
        'Get-PurviewAdministrativeUnit',
        'Get-PurviewAdminAuditLogConfig',
        'Get-PurviewAlertPolicy',
        'Get-PurviewAuditEventAggregate',
        'Get-PurviewAuditOverview',
        'Get-PurviewAuditSearchResult',
        'Get-PurviewAuditSearchSummary',
        'Get-PurviewAppRetentionPolicy',
        'Get-PurviewAutoSensitivityLabelPolicy',
        'Get-PurviewAuditStatus',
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
        'Get-PurviewComplianceManagerAutomation',
        'Get-PurviewComplianceManagerOverview',
        'Get-PurviewConnection',
        'Get-PurviewCopilotDataShareSetting',
        'Get-PurviewDataSecurityOverview',
        'Get-PurviewDataConnector',
        'Get-PurviewDataConnectorStatus',
        'Get-PurviewDevice',
        'Get-PurviewDeviceFilter',
        'Get-PurviewDeviceHealth',
        'Get-PurviewEndpointDlpMachineStatusHistory',
        'Get-PurviewDevicePackage',
        'Get-PurviewReceivedShare',
        'Get-PurviewDlpAlertAggregationSetting',
        'Get-PurviewDlpEmailTemplate',
        'Get-PurviewDlpPowerAutomateWorkflow',
        'Get-PurviewDlpCompliancePolicy',
        'Get-PurviewDlpAlertInsight',
        'Get-PurviewDlpComplianceRule',
        'Get-PurviewDlpEdmSchema',
        'Get-PurviewDlpFileQuarantineSetting',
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
        'Get-PurviewEndpointDlpNetworkShareCoverageSetting',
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
        'Get-PurviewInformationBarrierAnalyticsSetting',
        'Get-PurviewInformationBarrierPolicyApplication',
        'Get-PurviewInformationBarrierPolicy',
        'Get-PurviewInformationBarrierSegment',
        'Get-PurviewInvestigation',
        'Get-PurviewInsiderRiskCloudAppStatus',
        'Get-PurviewInsiderRiskCustomIndicator',
        'Get-PurviewInsiderRiskIndicatorLimit',
        'Get-PurviewInsiderRiskSetting',
        'Get-PurviewInsiderRiskPolicy',
        'Get-PurviewInsiderRiskPolicyScoringDefault',
        'Get-PurviewInsiderRiskTenantStatus',
        'Get-PurviewJournalRule',
        'Get-PurviewMipSavedQuery',
        'Get-PurviewNodocSpecCandidate',
        'Get-PurviewOcrSetting',
        'Get-PurviewPremiumUsage',
        'Get-PurviewRecordsManagementSetting',
        'Get-PurviewRemovableMediaGroup',
        'New-PurviewAdaptiveScope',
        'New-PurviewInformationBarrierPolicy',
        'New-PurviewInformationBarrierSegment',
        'Remove-PurviewAdaptiveScope',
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
        'Get-PurviewRetentionLabel',
        'Get-PurviewRetentionLabelPolicy',
        'Get-PurviewRetentionPolicy',
        'Remove-PurviewRemovableMediaGroup',
        'Get-PurviewRoleDefinition',
        'Get-PurviewRoleGroup',
        'Get-PurviewSensitivityLabel',
        'Get-PurviewSensitivityLabelPolicy',
        'Get-PurviewSpaAuthCode',
        'Get-PurviewTrainableClassifier',
        'Invoke-PurviewRestMethod',
        'Search-PurviewActivityExplorer',
        'Search-PurviewCatalog',
        'Set-PurviewConnectionSettings',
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
        'Set-PurviewRemovableMediaGroup',
        'Start-PurviewInformationBarrierPolicyApplication',
        'Test-PurviewAdaptiveScopePermission',
        'Test-PurviewAdministrativeUnitPermission',
        'Test-PurviewCommunicationComplianceCapability',
        'Test-PurviewRoleGroupPermission',
        'Update-PurviewConnectionSettings'
    )

    PrivateData       = @{

        PSData = @{

            Tags         = @('Purview', 'MicrosoftPurview', 'Compliance', 'PowerShell', 'Community')

            LicenseUri   = 'https://github.com/MSCloudInternals/PurviewInternals/blob/main/LICENSE'

            ProjectUri   = 'https://github.com/MSCloudInternals/PurviewInternals'

            ReleaseNotes = 'Initial private PurviewInternals build with portal authentication, route discovery metadata, nodoc spec normalization helpers, generic request wrappers, discovery tooling, stable administrative unit inventory and permission probing, adaptive scope permission probing, Communication Compliance overview, service setting, notice template, policy, setting, and capability coverage, data connector catalog and status with tenant license, device inventory, device filters, device health, and package access, Entra role, OCR settings, Purview account, alert policy, audit configuration plus search summary and event aggregation, Data Catalog type definition and search, Compliance Manager, DLP Activity Explorer search, alert aggregation, custom email template inventory, file quarantine, Power Automate workflow inventory, endpoint just-in-time protection read/write/remove lifecycle support, and Information Barriers analytics, segment, policy, policy-application, create, disable, remove, and apply support, endpoint DLP settings plus advanced classification, always-on diagnostics read/write, audit-file-activity, business justification, default path exclusions, evidence collection, network share coverage, on-demand diagnostics collection, onboarded-server support, path exclusion read/write, application group read/write, cloud service domain read/write, unallowed application read/write, unallowed browser read/write, removable media, printer group, and file extension group coverage, DSI investigation, eDiscovery, home insights, Information Protection, Insider Risk policy plus tenant status, cloud app status, indicator, indicator limit, scoring-default, and settings coverage, premium usage, role definitions and role group permissions, retention, Exchange legacy, records management, and trainable classifier cmdlets, plus preview adaptive scope, AI recommendation, AI setting, AI baseline, and app retention discovery.'
        }
    }
}
