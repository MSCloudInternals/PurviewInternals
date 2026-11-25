# PurviewInternals

PowerShell tooling for interacting with the Microsoft Purview portal.

This repository now contains a working private module scaffold modeled after the proven layouts in `M365Internals` and `xdrinternals`, with Purview-specific connection state, request helpers, discovery metadata, and evidence-backed read-only cmdlet slices.

## Current scope

- `purview.microsoft.com` connection state built around the Purview `sccauth` cookie
- interactive Chromium/Edge browser bootstrap that captures `sccauth` or falls back through ESTS bootstrap
- dedicated same-origin portal and `/apiproxy/` request helpers
- dedicated token-backed Purview service request helper for `api.purview-service.microsoft.com`
- registry-backed route metadata under `build\metadata\purview-surface-registry.json`
- nodoc inventory normalization via `Get-PurviewNodocSpecCandidate`
- stable read-only cmdlets validated against live Purview traffic:
  - `Get-PurviewAdministrativeUnit`
  - `Get-PurviewCachedRole`
  - `Get-PurviewAccessToken`
  - `Get-PurviewAdaptiveScope`
  - `Test-PurviewAdaptiveScopePermission`
  - `Get-PurviewSpaAuthCode`
  - `Get-PurviewAdminAuditLogConfig`
  - `Get-PurviewAlertPolicy`
  - `Get-PurviewAuditEventAggregate`
  - `Get-PurviewAuditOverview`
  - `Get-PurviewAuditSearchResult`
  - `Get-PurviewAuditSearchSummary`
  - `Get-PurviewAccount`
  - `Get-PurviewAccountFeature`
  - `Get-PurviewAccountPermission`
  - `Get-PurviewCatalogOverview`
  - `Get-PurviewCatalogTypeDefinition`
  - `Get-PurviewCollectionPermission`
  - `Get-PurviewReceivedShare`
  - `Get-PurviewAuditStatus`
  - `Get-PurviewTrainableClassifier`
  - `Get-PurviewRecordsManagementSetting`
  - `Get-PurviewRetentionLabel`
  - `Get-PurviewRetentionLabelPolicy`
  - `Get-PurviewRetentionPolicy`
  - `Get-PurviewSensitivityLabel`
  - `Get-PurviewSensitivityLabelPolicy`
  - `Get-PurviewAutoSensitivityLabelPolicy`
  - `Get-PurviewCommunicationComplianceOverview`
  - `Get-PurviewCommunicationComplianceNoticeTemplate`
  - `Get-PurviewCommunicationCompliancePolicy`
  - `Get-PurviewCommunicationComplianceServiceSetting`
  - `Get-PurviewCommunicationComplianceSetting`
  - `Get-PurviewComplianceManagerOverview`
  - `Get-PurviewComplianceManagerAutomation`
  - `Get-PurviewDataConnector`
  - `Get-PurviewDataConnectorStatus`
  - `Get-PurviewDataSecurityOverview`
  - `Get-PurviewDevice`
  - `Get-PurviewDeviceFilter`
  - `Get-PurviewDeviceHealth`
  - `Get-PurviewDevicePackage`
  - `Get-PurviewDlpAlertAggregationSetting`
  - `Get-PurviewDlpEmailTemplate`
  - `Get-PurviewDlpPowerAutomateWorkflow`
  - `Get-PurviewOcrSetting`
  - `Get-PurviewDlpFileQuarantineSetting`
  - `Get-PurviewFileQuarantineSite`
  - `Disable-PurviewInformationBarrierPolicy`
  - `Get-PurviewInformationBarrierAnalyticsSetting`
  - `Get-PurviewInformationBarrierPolicyApplication`
  - `Get-PurviewInformationBarrierPolicy`
  - `Get-PurviewInformationBarrierSegment`
  - `Get-PurviewInvestigation`
  - `Get-PurviewEndpointDlpApplicationGroup`
  - `Get-PurviewEndpointDlpAdvancedClassificationSetting`
  - `Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting`
  - `Get-PurviewEndpointDlpAuditFileActivitySetting`
  - `Get-PurviewEndpointDlpBusinessJustificationSetting`
  - `Get-PurviewEndpointDlpCloudServiceDomain`
  - `Get-PurviewEndpointDlpDefaultPathExclusionSetting`
  - `Get-PurviewEndpointDlpEvidenceCollectionSetting`
  - `Get-PurviewEndpointDlpFileExtensionGroup`
  - `Get-PurviewEndpointDlpJustInTimeProtectionSetting`
  - `Get-PurviewEndpointDlpNetworkShareCoverageSetting`
  - `Get-PurviewEndpointDlpOnDemandDiagnosticsSetting`
  - `Get-PurviewEndpointDlpOnboardedServerSetting`
  - `Get-PurviewEndpointDlpPathExclusion`
  - `Get-PurviewEndpointDlpPrinterGroup`
  - `Get-PurviewEndpointDlpSetting`
  - `Get-PurviewEndpointDlpUnallowedApplication`
  - `Get-PurviewEndpointDlpUnallowedBrowser`
  - `Set-PurviewEndpointDlpApplicationGroup`
  - `Set-PurviewEndpointDlpAdvancedClassificationSetting`
  - `Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting`
  - `Set-PurviewEndpointDlpAuditFileActivitySetting`
  - `Set-PurviewEndpointDlpBusinessJustificationSetting`
  - `Set-PurviewEndpointDlpJustInTimeProtectionSetting`
  - `Remove-PurviewEndpointDlpApplicationGroup`
  - `Remove-PurviewEndpointDlpJustInTimeProtectionSetting`
  - `Set-PurviewEndpointDlpCloudServiceDomain`
  - `Set-PurviewEndpointDlpDefaultPathExclusionSetting`
  - `Set-PurviewEndpointDlpEvidenceCollectionSetting`
  - `Remove-PurviewEndpointDlpCloudServiceDomain`
  - `Set-PurviewEndpointDlpNetworkShareCoverageSetting`
  - `Set-PurviewEndpointDlpOnDemandDiagnosticsSetting`
  - `Set-PurviewEndpointDlpUnallowedApplication`
  - `Remove-PurviewEndpointDlpUnallowedApplication`
  - `Set-PurviewEndpointDlpUnallowedBrowser`
  - `Remove-PurviewEndpointDlpUnallowedBrowser`
  - `Set-PurviewEndpointDlpOnboardedServerSetting`
  - `Set-PurviewEndpointDlpPathExclusion`
  - `Remove-PurviewEndpointDlpPathExclusion`
  - `Set-PurviewDlpAlertAggregationSetting`
  - `Set-PurviewDlpFileQuarantineSetting`
  - `Get-PurviewInsiderRiskCloudAppStatus`
  - `Get-PurviewInsiderRiskCustomIndicator`
  - `Get-PurviewInsiderRiskIndicatorLimit`
  - `Get-PurviewInsiderRiskSetting`
  - `Get-PurviewInsiderRiskPolicyScoringDefault`
  - `Get-PurviewDlpCompliancePolicy`
  - `Get-PurviewDlpComplianceRule`
  - `Get-PurviewDlpAlertInsight`
  - `Get-PurviewDlpSetting`
  - `Get-PurviewDlpSensitiveInformationType`
  - `Get-PurviewEntraRole`
  - `Get-PurviewEDiscoveryCase`
  - `Get-PurviewEDiscoveryRoleMapping`
  - `Get-PurviewExchangeRetentionPolicy`
  - `Get-PurviewExchangeRetentionTag`
  - `Get-PurviewInsiderRiskPolicy`
  - `Get-PurviewInsiderRiskTenantStatus`
  - `Get-PurviewJournalRule`
  - `Get-PurviewPremiumUsage`
  - `New-PurviewAdaptiveScope`
  - `New-PurviewInformationBarrierPolicy`
  - `New-PurviewInformationBarrierSegment`
  - `Get-PurviewRemovableMediaGroup`
  - `Remove-PurviewAdaptiveScope`
  - `Remove-PurviewInformationBarrierPolicy`
  - `Remove-PurviewInformationBarrierSegment`
  - `Set-PurviewEndpointDlpFileExtensionGroup`
  - `Set-PurviewEndpointDlpPrinterGroup`
  - `Remove-PurviewEndpointDlpFileExtensionGroup`
  - `Remove-PurviewEndpointDlpPrinterGroup`
  - `Get-PurviewRoleGroup`
  - `Get-PurviewRoleDefinition`
  - `Set-PurviewRemovableMediaGroup`
  - `Remove-PurviewRemovableMediaGroup`
  - `Search-PurviewCatalog`
  - `Search-PurviewActivityExplorer`
  - `Test-PurviewAdministrativeUnitPermission`
  - `Test-PurviewCommunicationComplianceCapability`
  - `Test-PurviewRoleGroupPermission`
  - `Start-PurviewInformationBarrierPolicyApplication`
  - `Invoke-PurviewRestMethod`
- preview cmdlets still awaiting stronger live evidence:
  - `Get-PurviewAppRetentionPolicy`

## Layout

| Path | Purpose |
| --- | --- |
| `PurviewInternals\` | Module manifest, loader, public cmdlets, and internal helpers |
| `build\` | Discovery/build helpers and derived metadata artifacts |
| `tests\` | Pester harness, module tests, helper tests, and YAML fixtures |

## Usage

```powershell
Import-Module .\PurviewInternals\PurviewInternals.psd1 -Force

# Preferred interactive flow
Connect-PurviewPortal

# Manual cookie bootstrap
Set-PurviewConnectionSettings -SccAuth '<sccauth>' -SkipValidation

Get-PurviewCachedRole
Test-PurviewAdaptiveScopePermission
Get-PurviewAdaptiveScope -Mode Enforce
Get-PurviewAdministrativeUnit
Get-PurviewAdministrativeUnit -RestrictedOnly
Test-PurviewAdministrativeUnitPermission
New-PurviewAdaptiveScope -Name 'Pilot Users' -RawQuery "Department -eq 'Research'" -PassThru
Remove-PurviewAdaptiveScope -Identity 'Pilot Users' -Confirm:$false
Get-PurviewAdminAuditLogConfig
Get-PurviewAlertPolicy
Get-PurviewAuditEventAggregate
Get-PurviewAuditOverview
Get-PurviewAuditSearchResult
Get-PurviewAuditSearchSummary
Get-PurviewAccount
Get-PurviewAccountFeature
Get-PurviewAccountPermission -AllowedOnly
Get-PurviewCatalogOverview
Get-PurviewCatalogTypeDefinition -TypeCategory Entity
Get-PurviewCollectionPermission -Action 'Microsoft.Purview/*'
Get-PurviewReceivedShare
Search-PurviewCatalog -Keyword 'azure'
Get-PurviewAuditStatus
Get-PurviewTrainableClassifier
Get-PurviewTrainableClassifier -Detailed
Get-PurviewRecordsManagementSetting
Get-PurviewRetentionLabel
Get-PurviewRetentionLabelPolicy
Get-PurviewRetentionPolicy
Get-PurviewExchangeRetentionPolicy
Get-PurviewExchangeRetentionTag
Get-PurviewSensitivityLabel
Get-PurviewSensitivityLabelPolicy
Get-PurviewAutoSensitivityLabelPolicy
Get-PurviewCommunicationComplianceOverview
Get-PurviewCommunicationComplianceNoticeTemplate
Get-PurviewCommunicationCompliancePolicy
Get-PurviewCommunicationComplianceServiceSetting
Get-PurviewCommunicationComplianceSetting
Test-PurviewCommunicationComplianceCapability
Get-PurviewDataConnector
Get-PurviewDataConnector -Category 'Instant Messaging' -PartnerBuiltOnly
Get-PurviewDataConnectorStatus
Get-PurviewDataConnectorStatus -TenantName 'Contoso'
Get-PurviewDevice
Get-PurviewDeviceFilter
Get-PurviewDeviceHealth
Get-PurviewDevice -ActiveOnly -OsPlatform Windows11
Get-PurviewDevicePackage
Get-PurviewDevicePackage -PackageType Offboarding
Get-PurviewDlpAlertAggregationSetting
Get-PurviewDlpEmailTemplate
Get-PurviewDlpPowerAutomateWorkflow
Search-PurviewActivityExplorer -StartTime (Get-Date).AddDays(-1) -EndTime (Get-Date)
Get-PurviewDlpFileQuarantineSetting
Get-PurviewFileQuarantineSite -Search 'Security' -Top 10
Get-PurviewInformationBarrierAnalyticsSetting
Get-PurviewInformationBarrierSegment
Get-PurviewInformationBarrierPolicy
Get-PurviewInformationBarrierPolicyApplication
New-PurviewInformationBarrierSegment -Name 'Research' -UserGroupFilter "Department -eq 'Research'" -PassThru -Confirm:$false
New-PurviewInformationBarrierPolicy -Name 'Research-HR' -AssignedSegment 'Research' -SegmentsBlocked 'HumanResources' -PassThru -Confirm:$false
Disable-PurviewInformationBarrierPolicy -Identity '55555555-5555-5555-5555-555555555555' -PassThru -Confirm:$false
Start-PurviewInformationBarrierPolicyApplication -Confirm:$false
Get-PurviewOcrSetting
Get-PurviewJournalRule
Get-PurviewDlpCompliancePolicy
Get-PurviewDlpCompliancePolicy -Summary
Set-PurviewDlpAlertAggregationSetting -Enabled $true -PassThru
Set-PurviewDlpFileQuarantineSetting -Location 'https://contoso.sharepoint.com/sites/security' -Message 'Files were quarantined by DLP.' -PassThru
Get-PurviewDlpSetting
Get-PurviewEndpointDlpApplicationGroup
Get-PurviewEndpointDlpAdvancedClassificationSetting
Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting
Get-PurviewEndpointDlpAuditFileActivitySetting
Get-PurviewEndpointDlpBusinessJustificationSetting
Get-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows
Get-PurviewEndpointDlpEvidenceCollectionSetting
Get-PurviewEndpointDlpJustInTimeProtectionSetting
Get-PurviewEndpointDlpNetworkShareCoverageSetting
Get-PurviewEndpointDlpOnDemandDiagnosticsSetting
Get-PurviewEndpointDlpOnboardedServerSetting
Get-PurviewEndpointDlpPathExclusion -Platform Windows
Get-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/opt/*'
Set-PurviewEndpointDlpApplicationGroup -Name 'Copilot App Group' -Application @(
    @{ Name = 'Copilot Group App'; ExecutableName = 'copilotgroupapp.exe' }
) -PassThru
Set-PurviewEndpointDlpAdvancedClassificationSetting -Enabled $true -BandwidthLimitEnabled $true -DailyBandwidthLimitInMb 1000 -PassThru
Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -Enabled $true -RetentionDays 90 -MaximumStoragePerDeviceInMb 1024 -PassThru
# JIT enable/disable is validated, but advanced fallback-action updates are not promoted yet.
Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -PassThru
Remove-PurviewEndpointDlpJustInTimeProtectionSetting -PassThru
# The portal currently labels on-demand collection as a preview feature, but the toggle is live-backed.
Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true -PassThru
Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -PassThru
Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows -Enabled $true -PassThru
Set-PurviewEndpointDlpEvidenceCollectionSetting -Enabled $true -RetentionDays 60 -PassThru
Set-PurviewEndpointDlpNetworkShareCoverageSetting -Enabled $true -PassThru
Set-PurviewEndpointDlpOnboardedServerSetting -Enabled $false -PassThru
# Set-PurviewEndpointDlpPathExclusion is additive for the selected platform; it preserves existing exclusions.
Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\Temp', 'C:\SensitiveLogs' -PassThru
Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/opt/test' -PassThru
Remove-PurviewEndpointDlpApplicationGroup -Name 'Copilot App Group' -Confirm:$false
Set-PurviewEndpointDlpBusinessJustificationSetting -Mode OnlyShowDefaultOptions -PassThru
Get-PurviewEndpointDlpCloudServiceDomain
Get-PurviewEndpointDlpSetting
Get-PurviewEndpointDlpUnallowedApplication
Get-PurviewEndpointDlpUnallowedBrowser
Set-PurviewEndpointDlpCloudServiceDomain -Domain 'contoso.example' -PassThru
Set-PurviewEndpointDlpCloudServiceDomain -Domain 'trusted.contoso.example' -RestrictionMode Allow -PassThru
Remove-PurviewEndpointDlpCloudServiceDomain -Domain 'contoso.example' -Confirm:$false
Remove-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\SensitiveLogs' -Confirm:$false
Set-PurviewEndpointDlpUnallowedApplication -Name 'Copilot App' -Executable 'copilotapp.exe' -PassThru
Remove-PurviewEndpointDlpUnallowedApplication -Name 'Copilot App' -Confirm:$false
Set-PurviewEndpointDlpUnallowedBrowser -Name 'Copilot Browser' -Executable 'copilotbrowser.exe' -PassThru
Remove-PurviewEndpointDlpUnallowedBrowser -Name 'Copilot Browser' -Confirm:$false
Get-PurviewEndpointDlpPrinterGroup
Get-PurviewEndpointDlpFileExtensionGroup
Get-PurviewRemovableMediaGroup
Set-PurviewEndpointDlpPrinterGroup -Name 'Copilot Printers' -Printer @(
    @{ Alias = 'Copilot Friendly Printer'; FriendlyPrinterName = 'Copilot Friendly Printer' }
)
Set-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -Extension @('.cad', '.step')
Set-PurviewRemovableMediaGroup -Name 'Allowed USB Keys' -RemovableMedia @(
    @{ Alias = 'Finance USB'; SerialNumberId = 'finance-usb-001' }
)
Remove-PurviewEndpointDlpPrinterGroup -Name 'Copilot Printers' -Confirm:$false
Remove-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -Confirm:$false
Remove-PurviewRemovableMediaGroup -Name 'Allowed USB Keys' -Confirm:$false
Get-PurviewEntraRole
Get-PurviewEntraRole -AssignedOnly
Get-PurviewEDiscoveryRoleMapping
Get-PurviewEDiscoveryCase
Get-PurviewRoleDefinition -Permission 'microsoft.compliance/ComplianceCase*'
Get-PurviewRoleGroup
Get-PurviewRoleGroup -Name 'Organization*' -Detailed
Test-PurviewRoleGroupPermission
Get-PurviewComplianceManagerOverview
Get-PurviewDataSecurityOverview
Get-PurviewDlpAlertInsight
Get-PurviewInvestigation
Get-PurviewInsiderRiskTenantStatus
Get-PurviewInsiderRiskCloudAppStatus
Get-PurviewInsiderRiskIndicatorLimit
Get-PurviewInsiderRiskCustomIndicator
Get-PurviewInsiderRiskSetting
Get-PurviewInsiderRiskSetting -Detailed
Get-PurviewInsiderRiskPolicyScoringDefault
Get-PurviewPremiumUsage
Get-PurviewAIRecommendation
Get-PurviewAIRecommendation -Scenario Oversharing
Get-PurviewAIBaselineSummary
```

## Guardrails

- nodoc specs are treated as helper inventories only, never as ground truth
- only routes with live/browser-capture or strong reference-repo evidence are marked stable in the registry
- the DLP and Compliance Manager cmdlets in this module are only promoted to stable after direct Playwright-backed capture from `purview.microsoft.com`
- the Insider Risk settings cmdlets are promoted only after direct Playwright-backed capture from `settings/application-settings/insiderriskmgmt`, including the required `settings_appview@scc-runtime` header profile and live tenant-status, MCAS, and extensible-indicator probes
- the Communication Compliance and eDiscovery cmdlets in this module are promoted after authenticated Playwright-backed fetch/replay from their settings pages; the Communication Compliance settings slice now includes the live `/settings/application-settings/cc` page profile, notice-template list, privacy/cross-policy/preservation settings, and capability probe, while `Get-PurviewEDiscoveryCase` still reflects a live empty-case tenant capture
- the role-group cmdlets are promoted only after direct Playwright-backed capture from `settings/purviewpermissions`, including replay validation for the `purviewpermissions@permission` page header profile and the live `ComplianceAuthServer` role-group list, detail, assignment, and permission probes
- the Microsoft Entra role cmdlet is promoted only after direct Playwright-backed capture from `settings/purviewaadpermissions`, including replay validation for the `purviewaadpermissions@scc` page header profile and the populated `POST /api/m365/platform/permissions/GetAll` response
- the data connector cmdlet is promoted only after direct Playwright-backed capture from `settings/dataconnector_allconnectors`, including the `dataconnector_allconnectors@datagovernance` page header profile and the live connector catalog route that requires `x-servicetype: Ingestion`
- the data connector status cmdlet is promoted only after direct Playwright-backed capture from `settings/dataconnector_myconnectors`, including the `dataconnector_myconnectors@datagovernance` page header profile, the live provisioning + license-status + job-list routes, explicit handling for the required tenant display name input, and the tenant-license probe captured from `settings/dataconnector_allconnectors`
- the device inventory and filter cmdlets are promoted only after direct Playwright-backed capture from `settings/devices`, including the `Devices@wicd-cloud` page header profile plus the live `mtp/ndr/dlpmachines` inventory and `mtp/ndr/dlpmachines/filters` metadata routes
- the device health cmdlet is promoted only after direct Playwright-backed capture from `settings/reportdeviceshealth`, including the `reportdeviceshealth@mip` page header profile and the live `mtp/ndr/dlpmachines/count` report queries
- the device package cmdlet is promoted only after direct Playwright-backed capture from `settings/deviceonboarding` and `settings/deviceoffboarding`, including the `Onboarding@wicd-cloud` / `Offboarding@wicd-cloud` page header profiles and the live `WdatpPublicApi/dlp/onboard/sasuri` package endpoint
- the OCR settings cmdlet is promoted only after direct Playwright-backed capture from `settings/opticalcharacterrecognition`, including the `opticalcharacterrecognition@mip` page header profile and the live `di/find/OcrConfiguration` route
- the endpoint DLP settings cmdlets are promoted only after direct Playwright-backed capture from `settings/application-settings/datalossprevention`, including replay validation for the `settings_appview@scc-runtime` header profile, the live `di/find/PolicyConfig` read model, and the `Set-PolicyConfig` path-exclusion, default-path-exclusion, removable-media, printer-group, file-extension-group, application-group, cloud-service-domain, and adjacent settings mutations sent through the Purview admin `InvokeCommand` surface with `x-servicetype: Ucc`
- the administrative unit inventory and permission cmdlets are promoted only after direct Playwright-backed capture from `settings/administrativeUnit`, including replay validation for the `administrativeUnit@permission` page header profile, the proxied Microsoft Graph administrative-unit list route, and the live `AdministrativeUnitExtension/Get` permission probe
- the adaptive scope surface is promoted after direct Playwright-backed populated capture from `settings/adaptivescope`, including disposable `New-AdaptiveScope` and `Remove-AdaptiveScope` validation through the Purview admin `InvokeCommand` endpoint and replay validation for the `adaptivescope@permission` page header profile
- the audit cmdlets in this module are promoted after direct Playwright-backed capture from the `audit/auditsearch` shell, including replay validation for the page-specific `auditsearch@auditlogsearch` header profile and the default `AuditLogSearch?pageSize=150` result envelope
- the alert policy cmdlet in this module is promoted after direct Playwright-backed capture from the `compliancealerts/compliancealerts` shell, including replay validation for the page-specific `compliancealerts@scc` header profile
- the Information Protection cmdlets in this module are likewise only promoted after direct Playwright-backed capture from the Information Protection settings page
- the trainable classifier cmdlet is promoted only after direct Playwright-backed capture from the Data Lifecycle Management trainable-classifiers page, including replay validation for the required XSRF-backed request headers
- the retention cmdlets in this module are likewise only promoted after direct Playwright-backed capture from the Data Lifecycle Management labels and retention policy pages; `Get-PurviewRetentionLabel` currently reflects a live empty-state tenant capture
- the Exchange legacy cmdlets are promoted only after direct Playwright-backed capture from the Exchange legacy retention and journaling pages, including replay validation for the Purview admin `InvokeCommand` surface and its XSRF-backed request headers
- the Data Security Investigations cmdlet is promoted only after direct Playwright-backed capture from the DSI overview page plus direct `Invoke-WebRequest` replay validation against the `dsiOverview@dsi` page header profile
- the home insights cmdlets are promoted only after direct Playwright-backed capture from the Purview home page, including replay validation for the home-specific page/XSRF-backed insight headers
- the AI recommendation, AI setting, and AI baseline cmdlets are promoted only after authenticated Playwright-backed in-page fetch validation from the Purview home page, including the XSRF-backed home header profile and the live `PurviewForAI` + `AIBaselineSummary` payloads
- the records management settings cmdlet is promoted from direct Playwright-backed capture of the records-management settings page, including the SharePoint policy proxy calls and the header profile they require
- the premium usage cmdlet is promoted only after direct Playwright-backed capture from Usage center premium plus direct `Invoke-WebRequest` replay validation against the `licenseUsage@cbill` page header profile
- the Purview account cmdlets are promoted only after direct Playwright-backed capture from the account settings shell, including bearer-token replay against `api.purview-service.microsoft.com`
- the Data Catalog cmdlets are promoted only after direct Playwright-backed capture from the Data Catalog home and search shells, including bearer-token replay against the Atlas `typedefs` route, the 2023-02-01-preview catalog search routes used for both overview facets and keyword search, and the root collection-permission probe; this slice requires a provisioned Data Catalog or Data Governance account to return data
- `Get-PurviewRetentionLabelPolicy` is promoted from the live `RetentionCompliancePolicy` list route used by the label-policies page after creating a disposable label-publishing policy and replaying the populated list response
- `Get-PurviewAppRetentionPolicy` remains preview because `AppRetentionCompliancePolicy` still returned live `NoContent` even after the tenant contained a visible label-publishing policy
- write-capable Purview cmdlets remain tightly scoped to live-validated endpoint DLP settings and group flows until more admin mutation routes are captured and replayed safely

## Tests

The harness requires Pester 5.x (the existing tests use its mock-assertion
compatibility commands). It selects that major version explicitly even when
Pester 6 is also installed.

Run the local Pester harness:

```powershell
pwsh -File .\tests\pester.ps1
```

## Complete inventories and audit results

Existing commands still retrieve one page by default. Use `-All` to avoid
manually assembling device inventories or calculating audit summaries from
only the first page:

```powershell
Get-PurviewDevice -All -ActiveOnly -DlpEnabledOnly
Get-PurviewDevice -All -Name '*finance*' -PageSize 50
Get-PurviewDevice -All -BandwidthExceededOnly

$page = Get-PurviewAuditSearchResult
Get-PurviewAuditSearchResult -ContinuationToken $page.ContinuationToken
Get-PurviewAuditSearchResult -All
Get-PurviewAuditSearchSummary -All
Get-PurviewAuditEventAggregate -All -By User -Top 20
Get-PurviewAuditOverview -All
```

Device paging starts at `-PageIndex` (1 by default) and stops at a short or empty
server page. Local filters apply to the complete retrieved inventory, so a page
with no matches does not end retrieval. Duplicate machine identifiers or missing
identifiers cause an explicit error rather than an incomplete inventory.

Audit paging follows the opaque continuation header, including through empty
pages. `-ContinuationToken` can be combined with `-All` to retrieve the remaining
pages. `Records` and `RecordCount` describe the combined results; page-specific
metadata describes the last response, and `Raw` is an array of all responses
with `-All` (the original response object otherwise). These commands page the
existing audit result endpoint; they do not create or run a new audit search.
Repeated tokens and request failures terminate with an error without emitting
partial results. Retrieval is not a point-in-time snapshot; retry if the device
inventory changes during paging.

Device records also expose the live-observed `HasDlpACBandwidthExceeded` signal
and `DefenderMoCampVersion` directly rather than requiring inspection of `Raw`.
An absent bandwidth flag remains `$null` (unknown), not `$false`;
`-BandwidthExceededOnly` selects only explicitly reported `$true` flags.

### October 2026 nodoc review

The M365 Admin Center inventory documents Purview AI findings, AI baseline,
DLP policies, sensitive information types, and portal bootstrap routes. Their
Purview equivalents are already implemented here. M365 support, billing,
integrated-app, and user-management APIs belong to the M365 Admin Center module,
not this module's Purview authentication and route registry.

The updated Purview inventory also describes endpoint DLP machine status history
and retained response-shape evidence. Status-history reporting is a useful
follow-up candidate, but the documented 30-day request returned HTTP 400 during
authenticated validation and has not been exposed as a working command.

Read-only live validation on October 31 used the app browser's SSO session:
device `pageSize=1` requests returned five distinct records followed by an empty
sixth page, and the default-size request returned the same inventory count.
The audit endpoint returned HTTP 200 with an empty `pageResult` array and no
continuation token. Nonempty audit continuation, error handling, and aggregation
are covered by synthetic regression tests rather than claimed as live-populated
validation. Browser validation replays the module's route/header shapes; it does
not establish that standalone Edge authentication succeeds in every environment.

## Maintainer discovery workflow

The repo now includes a minimal registry-backed Playwright capture workflow under `build\` and `tests\playwright\`:

```powershell
# 1. Generate a minimal Playwright storage state from a live Purview sccauth value
pwsh -File .\build\export-purview-playwright-storage-state.ps1 -SccAuth '<sccauth>'

#    Or build that storage state from a broader browser cookie export
pwsh -File .\build\export-purview-playwright-storage-state.ps1 -CookieJarPath .\TestResults\Artifacts\purview-live-cookie-jar.json

# 2. Generate discovery + capture plans from the registry
pwsh -File .\build\export-purview-discovery-plan.ps1 -PlanIds portal-bootstrap,audit-search,home-insights,dsi-overview,usage-center-premium,compliance-manager-settings,communication-compliance-settings,compliance-alerts,dlp-settings,endpoint-dlp-settings,ediscovery-settings,purview-entra-roles,adaptive-scopes,data-connectors,my-data-connectors,purview-permissions,administrative-units,devices,device-health,device-packages,optical-character-recognition,information-protection-settings,trainable-classifiers,exchange-legacy-admin,retention-labels,retention-policies,retention-label-policies,records-management-settings,account-settings,data-catalog -TenantId '<tenant-guid>'

# 3. Run the authenticated browser capture through the Playwright spec
pwsh -File .\build\run-purview-browser-capture.ps1 -PlanIds portal-bootstrap,audit-search,home-insights,dsi-overview,usage-center-premium,compliance-manager-settings,communication-compliance-settings,compliance-alerts,dlp-settings,endpoint-dlp-settings,ediscovery-settings,purview-entra-roles,adaptive-scopes,data-connectors,my-data-connectors,purview-permissions,administrative-units,devices,device-health,device-packages,optical-character-recognition,information-protection-settings,trainable-classifiers,exchange-legacy-admin,retention-labels,retention-policies,retention-label-policies,records-management-settings,account-settings,data-catalog -TenantId '<tenant-guid>' -StorageStatePath .\TestResults\Artifacts\purview-playwright-storage-state.json

#    Or let the capture runner build the storage state directly from the cookie export
pwsh -File .\build\run-purview-browser-capture.ps1 -PlanIds portal-bootstrap -TenantId '<tenant-guid>' -CookieJarPath .\TestResults\Artifacts\purview-live-cookie-jar.json -Headed

#    Or launch capture directly against an already signed-in Edge profile
pwsh -File .\build\run-purview-browser-capture.ps1 -PlanIds portal-bootstrap -TenantId '<tenant-guid>' -BrowserUserDataDir "$env:LOCALAPPDATA\Microsoft\Edge\User Data" -BrowserProfileDirectory Default -Headed

#    Or let Edge auto-bootstrap into a disposable profile and capture the
#    endpoint DLP file-extension / printer / removable-media create-edit-delete flows
pwsh -File .\build\run-purview-browser-capture.ps1 -PlanIds endpoint-dlp-settings -TenantId '<tenant-guid>' -BrowserUserDataDir "$env:TEMP\PurviewInternals-EdgeDiscovery" -BrowserChannel msedge -ExecuteMutationFlows
```

`build\PurviewSurfaceRegistry.ps1` turns the registry metadata into a discovery plan and a request replay plan. `build\run-purview-browser-capture.ps1` exports those plans, installs Playwright into a local runtime if needed, and executes `tests\playwright\purview-browser-capture.spec.js` with `build\playwright.discovery.config.js`. The spec delegates to `build\capture-purview-browser-endpoints.js`, which navigates an authenticated Purview shell context, replays the planned portal, proxy, and token-backed service requests, and writes captured route activity to `TestResults\Artifacts\purview-browser-captures.json`. When `-ExecuteMutationFlows` is supplied, the same workflow also runs the disposable endpoint DLP group create-edit-delete flows that capture the live `Set-PolicyConfig` request bodies for file extension groups, printer groups, and removable media groups.
