# PurviewInternals usage reference

Start with the [project README](../README.md) for installation and a first connection. This page covers session behavior, advanced examples, route qualification, and contributor workflows.

## Usage

The write examples use `-WhatIf` to preview the planned tenant change. Some cmdlets read current state to prepare that preview and require a connection.

If an admin write reports `PurviewAdminCommandOutcomeUnknown`, check the affected object or job in the Purview portal or with the matching `Get-Purview*` cmdlet before retrying. Use the client request ID in the error to correlate logs when available. The helper stops after an ambiguous failure and leaves the retry decision to the operator.

Use the emitted outcome error for incident triage. The write helper handles ordinary non-success HTTP statuses directly, including redirects stopped at the redirect limit. PowerShell's automatic `$Error` history can still retain details from terminating transport or parser failures, including rejected HTTPS-to-HTTP redirects. Review that history before sharing it. The module turns off `Invoke-WebRequest` debug output for admin writes, audit continuation requests, and session refresh. A failed session refresh emits `PurviewConnectionRefreshFailed` with reconnect guidance. Underlying refresh errors can still remain in PowerShell history. External tracing and diagnostics can still capture sensitive data.

Admin writes use a fresh PowerShell web session to prevent inherited retries. The module carries forward cookies, headers, the proxy object, credentials, certificates, and the user agent. PowerShell keeps some custom session settings internal, including proxy bypass, TLS protocol, and connection timeout. Those settings can differ on the fresh session.

`-TimeoutSeconds` is a single monotonic budget for browser setup, launch, local DevTools calls, sign-in polling, and any startup recovery. An empty poll remains pending. Explicit cancellation ends the attempt. A refused connection from the previously reached DevTools endpoint also ends the attempt and reports that the endpoint became unavailable. Recovery uses only time left in the original budget.

Browser launch and profile operations are synchronous OS calls. Their elapsed time counts toward the deadline. If one returns after expiry, the module goes straight to cleanup. Browser cleanup has separate bounded waits. Portal connection validation follows browser sign-in. The module reports fixed phases, outcomes, and elapsed time. PowerShell error history and external traces can still retain details from underlying failures.

On Linux, `Connect-PurviewPortal` looks in conventional system directories for Microsoft Edge, Google Chrome, Brave, or Chromium. Automatic discovery requires root-owned executable and directory paths that other users cannot write to, including along packaged symbolic links. For a custom installation you trust, specify `-BrowserPath`. The dedicated default profile is `$HOME/.config/PurviewInternals/BrowserProfile`. The module creates missing directories with owner-only permissions and verifies the effective user's ownership, private access at the user-data directory, and no group or other write access on the surrounding directories. It rejects symbolic links below the home directory. Linux automatic checks use the system `id`, `stat`, and `readlink` utilities. If the default profile cannot be verified, use `-PrivateSession` or select a new dedicated `-ProfilePath`. On Windows, the default remains `%LOCALAPPDATA%\PurviewInternals\BrowserProfile`. Use `-BrowserPath` to select an executable and `-ProfilePath` to select a different dedicated directory. Use the same browser when reusing a profile.

Run `Connect-PurviewPortal` again with the same browser and profile to reuse sign-in state that the browser still holds. The browser can prompt again. If the sign-in page offers a passkey, select and approve it through the normal browser or OS prompt. See the [passkey and profile-reuse qualification plan](../build/purview-browser-qualification.md#passkey-and-profile-reuse-qualification).

`-ResetProfile` now stops before accessing any profile because the module lacks a persistent ownership record. For a fresh temporary profile, remove `-ResetProfile` and use `-PrivateSession`. For a fresh persistent profile, omit `-ResetProfile` and use `-ProfilePath` with a new absolute directory dedicated to PurviewInternals. Keep the old directory intact.

`Get-PurviewConnection` reports `HasRetainedBrowserProfile` when Browser sign-in kept a profile and recorded fixed absolute paths for the profile and browser. `-PrivateSession` and temporary startup recovery leave `BrowserProfilePath` empty. The PowerShell web session from that sign-in remains usable. Manual and WebSession connections have no retained browser capability. An internal browser-context request that uses the active connection requires the recorded profile and executable to still exist. If it is unavailable, reconnect using a dedicated absolute `-ProfilePath` without `-PrivateSession`. A false `HasRetainedBrowserProfile` means the module offers no browser profile for reuse by the active connection. It does not establish that a profile was deleted.

After a browser launch attempt, a temporary profile may remain on disk and contain sensitive local browser state. Follow the [temporary-profile cleanup guidance](../build/purview-browser-qualification.md#temporary-profile-cleanup) before removing a directory.

Confirm the signed-in account and selected organization in the Purview portal before using a connection for a specific tenant. While a connection is active, `Connect-PurviewPortal -WebSession` and `Set-PurviewConnectionSettings -WebSession` require an independent cookie container for session priming and validation. Use a separate session for those operations, or run `Disconnect-PurviewPortal` before reconnecting with the same session. `-SkipValidation` can reuse the active container when both required cookies are already present at the root path on the Purview host.

During reconnect, an explicit `-TenantId` supplies the tenant routing headers for priming and validation. Omitting it leaves those headers unset for these requests. Purview copies the candidate's other session headers into a separate dictionary before either request and preserves the original dictionary's comparer. A successful reconnect keeps the detached dictionary and any request headers PowerShell added to it. A failed reconnect restores the original candidate dictionary. Other sessions that shared the original dictionary keep their headers. Account and resource-tenant verification require independent evidence.

Use `Get-Help Connect-PurviewPortal -Full` for connection options and examples. Run `Get-PurviewConnection -VerifyIdentity` after normal connection validation to corroborate the account and active tenant route through the exact portal session. It compares the Compliance Manager principal with Graph `/me` and checks the tenant route against Graph `/organization`, using a portal-issued token. The verification result contains the two verdicts and local connection flags. `Get-PurviewConnection -Status` reports the last current verdicts without sending requests. A refresh or replacement clears that evidence, and a workload-specific tenant override needs separate verification. For a supervised Parrot sign-in, follow the [browser qualification handoff](../build/purview-browser-qualification.md).

Run `Disconnect-PurviewPortal` to clear this PowerShell session's active module connection, request headers and cached access tokens. It returns only `WasConnected`, which is true if the module held a portal session. Repeating the command reports false. `Get-PurviewConnection` then returns no connection. Reconnect before running commands that use the active session.

The command releases the module's reference to a caller-supplied `WebRequestSession`. You can still use that object or explicitly reconnect with it. Browser profiles and browser or Entra sign-in stay available. A disconnect stops prepared requests at the module’s dispatch boundary and discards responses from the disconnected connection. Confirmed writes that read tenant state first check for an explicit disconnect or reconnect before writing or reading back. This covers the DLP settings and group changes, Information Barriers policy disable and removal, Information Barriers segment removal, and adaptive scope removal. For any other commands at a confirmation prompt, cancel the pending confirmation before changing connections and start a new invocation. Requests already handed to the transport can complete. Check the outcome before retrying an attempted write. Pending connection setup, refresh, or token acquisition cannot restore cleared module state.

```powershell
Import-Module ./PurviewInternals/PurviewInternals.psd1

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
New-PurviewAdaptiveScope -Name 'Pilot Users' -RawQuery "Department -eq 'Research'" -PassThru -WhatIf
Remove-PurviewAdaptiveScope -Identity 'Pilot Users' -WhatIf
Get-PurviewAdminAuditLogConfig
Get-PurviewAlertPolicy
Get-PurviewAuditEventAggregate -By User
Get-PurviewAuditOverview
$auditPage = Get-PurviewAuditSearchResult
if ($auditPage.HasMorePages) {
    Get-PurviewAuditSearchResult -ContinuationToken $auditPage.ContinuationToken
}
$auditPage | Get-PurviewAuditSearchSummary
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
Get-PurviewDevice -ActiveOnly -OsPlatform Windows11 -MaxPages 5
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
New-PurviewInformationBarrierSegment -Name 'Research' -UserGroupFilter "Department -eq 'Research'" -PassThru -WhatIf
New-PurviewInformationBarrierPolicy -Name 'Research-HR' -AssignedSegment 'Research' -SegmentsBlocked 'HumanResources' -PassThru -WhatIf
Disable-PurviewInformationBarrierPolicy -Identity '55555555-5555-5555-5555-555555555555' -PassThru -WhatIf
Start-PurviewInformationBarrierPolicyApplication -WhatIf
Get-PurviewOcrSetting
Get-PurviewJournalRule
Get-PurviewDlpCompliancePolicy
Get-PurviewDlpCompliancePolicy -Summary
Set-PurviewDlpAlertAggregationSetting -Enabled $true -PassThru -WhatIf
Set-PurviewDlpFileQuarantineSetting -Location 'https://contoso.sharepoint.com/sites/security' -Message 'Files were quarantined by DLP.' -PassThru -WhatIf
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
) -PassThru -WhatIf
Set-PurviewEndpointDlpAdvancedClassificationSetting -Enabled $true -BandwidthLimitEnabled $true -DailyBandwidthLimitInMb 1000 -PassThru -WhatIf
Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -Enabled $true -RetentionDays 90 -MaximumStoragePerDeviceInMb 1024 -PassThru -WhatIf
# JIT enable/disable is validated, but advanced fallback-action updates are not promoted yet.
Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -PassThru -WhatIf
Remove-PurviewEndpointDlpJustInTimeProtectionSetting -PassThru -WhatIf
# The portal currently labels on-demand collection as a preview feature, but the toggle is live-backed.
Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true -PassThru -WhatIf
Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -PassThru -WhatIf
Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows -Enabled $true -PassThru -WhatIf
Set-PurviewEndpointDlpEvidenceCollectionSetting -Enabled $true -RetentionDays 60 -PassThru -WhatIf
Set-PurviewEndpointDlpNetworkShareCoverageSetting -Enabled $true -PassThru -WhatIf
Set-PurviewEndpointDlpOnboardedServerSetting -Enabled $false -PassThru -WhatIf
# Set-PurviewEndpointDlpPathExclusion is additive for the selected platform; it preserves existing exclusions.
Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\Temp', 'C:\SensitiveLogs' -PassThru -WhatIf
Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/opt/test' -PassThru -WhatIf
Remove-PurviewEndpointDlpApplicationGroup -Name 'Copilot App Group' -WhatIf
Set-PurviewEndpointDlpBusinessJustificationSetting -Mode OnlyShowDefaultOptions -PassThru -WhatIf
Get-PurviewEndpointDlpCloudServiceDomain
Get-PurviewEndpointDlpSetting
Get-PurviewEndpointDlpUnallowedApplication
Get-PurviewEndpointDlpUnallowedBrowser
Set-PurviewEndpointDlpCloudServiceDomain -Domain 'contoso.example' -PassThru -WhatIf
Set-PurviewEndpointDlpCloudServiceDomain -Domain 'trusted.contoso.example' -RestrictionMode Allow -PassThru -WhatIf
Remove-PurviewEndpointDlpCloudServiceDomain -Domain 'contoso.example' -WhatIf
Remove-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\SensitiveLogs' -WhatIf
Set-PurviewEndpointDlpUnallowedApplication -Name 'Copilot App' -Executable 'copilotapp.exe' -PassThru -WhatIf
Remove-PurviewEndpointDlpUnallowedApplication -Name 'Copilot App' -WhatIf
Set-PurviewEndpointDlpUnallowedBrowser -Name 'Copilot Browser' -Executable 'copilotbrowser.exe' -PassThru -WhatIf
Remove-PurviewEndpointDlpUnallowedBrowser -Name 'Copilot Browser' -WhatIf
Get-PurviewEndpointDlpPrinterGroup
Get-PurviewEndpointDlpFileExtensionGroup
Get-PurviewRemovableMediaGroup
Set-PurviewEndpointDlpPrinterGroup -Name 'Copilot Printers' -Printer @(
    @{ Alias = 'Copilot Friendly Printer'; FriendlyPrinterName = 'Copilot Friendly Printer' }
) -WhatIf
Set-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -Extension @('.cad', '.step') -WhatIf
Set-PurviewRemovableMediaGroup -Name 'Allowed USB Keys' -RemovableMedia @(
    @{ Alias = 'Finance USB'; SerialNumberId = 'finance-usb-001' }
) -WhatIf
Remove-PurviewEndpointDlpPrinterGroup -Name 'Copilot Printers' -WhatIf
Remove-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -WhatIf
Remove-PurviewRemovableMediaGroup -Name 'Allowed USB Keys' -WhatIf
Get-PurviewEntraRole
Get-PurviewEntraRole -AssignedOnly
Get-PurviewEDiscoveryRoleMapping
Get-PurviewEDiscoveryCase
Get-PurviewEDiscoveryCase -Name 'Matter*' -Status Active | Select-Object id, displayName, status, caseType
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
- the Communication Compliance and eDiscovery cmdlets in this module are promoted after authenticated Playwright-backed fetch/replay from their settings pages; the Communication Compliance settings slice now includes the live `/settings/application-settings/cc` page profile, notice-template list, privacy/cross-policy/preservation settings, and capability probe, while the registered `Get-PurviewEDiscoveryCase` list route was qualified against an empty tenant capture. Its `-Name`, `-Status`, and `-Id` filters use the returned case metadata locally
- the role-group cmdlets are promoted only after direct Playwright-backed capture from `settings/purviewpermissions`, including replay validation for the `purviewpermissions@permission` page header profile and the live `ComplianceAuthServer` role-group list, detail, assignment, and permission probes
- the Microsoft Entra role cmdlet is promoted only after direct Playwright-backed capture from `settings/purviewaadpermissions`, including replay validation for the `purviewaadpermissions@scc` page header profile and the populated `POST /api/m365/platform/permissions/GetAll` response
- the data connector cmdlet is promoted only after direct Playwright-backed capture from `settings/dataconnector_allconnectors`, including the `dataconnector_allconnectors@datagovernance` page header profile and the live connector catalog route that requires `x-servicetype: Ingestion`
- the data connector status cmdlet is promoted only after direct Playwright-backed capture from `settings/dataconnector_myconnectors`, including the `dataconnector_myconnectors@datagovernance` page header profile, the live provisioning + license-status + job-list routes, explicit handling for the required tenant display name input, and the tenant-license probe captured from `settings/dataconnector_allconnectors`
- the device inventory and filter cmdlets are promoted only after direct Playwright-backed capture from `settings/devices`, including the `Devices@wicd-cloud` page header profile plus the live `mtp/ndr/dlpmachines` inventory and `mtp/ndr/dlpmachines/filters` metadata routes
- the device health cmdlet is promoted only after direct Playwright-backed capture from `settings/reportdeviceshealth`, including the `reportdeviceshealth@mip` page header profile and the live `mtp/ndr/dlpmachines/count` report queries
- the device package cmdlet is promoted only after direct Playwright-backed capture from `settings/deviceonboarding` and `settings/deviceoffboarding`, including the `Onboarding@wicd-cloud` / `Offboarding@wicd-cloud` page header profiles and the live `WdatpPublicApi/dlp/onboard/sasuri` package endpoint
- the OCR settings cmdlet is promoted only after direct Playwright-backed capture from `settings/opticalcharacterrecognition`, including the `opticalcharacterrecognition@mip` page header profile and the live `di/find/OcrConfiguration` route
- endpoint DLP captures cover the page header profile, the `di/find/PolicyConfig` read model, and selected `Set-PolicyConfig` request shapes with `x-servicetype: Ucc`. Successful UI captures for file extension, printer, and removable media groups document request shapes. Module write parity is tracked in [TODO.md](../TODO.md).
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
- historical write evidence includes disposable adaptive-scope operations and selected Endpoint DLP group flows. See [TODO.md](../TODO.md) for Endpoint DLP request parity and remaining validation.

## Device inventory and audit history paging

`Get-PurviewDevice` requests page index 1 by default, matching the initial device inventory request observed in the Purview portal. The cmdlet accepts an explicit `-PageIndex 0`. `-MaxPages` increases the scan from the one-page default before applying the local filters. A bounded Windows module run returned distinct inventory pages and stopped on an empty terminal page. Native portal paging is tracked separately in the [roadmap](roadmap.md).

By default, `Get-PurviewAuditSearchResult`, `Get-PurviewAuditSearchSummary`, and `Get-PurviewAuditEventAggregate` each read one history page. Pass the preceding result's `ContinuationToken` to read the next page for the same tenant. Use the same `-PageSize` when supplied. Follow `HasMorePages` rather than inferring continuation from the service-reported page number or total counts. The summary uses the search history creation time and search user when available. To summarize a page already in memory, pipe it to `Get-PurviewAuditSearchSummary` or pass it with `-InputObject`. Both forms work locally. `Get-PurviewAuditEventAggregate -By User -ContinuationToken $auditPage.ContinuationToken` groups that next page's search jobs by search user. Aggregate counts and percentages describe the selected page.

Token-bearing requests go only to the Purview audit history endpoint. If a request fails or the portal redirects, use `Connect-PurviewPortal` to reconnect and retry from the first page.

## Activity Explorer paging

`Search-PurviewActivityExplorer` emits individual records from one request by default. Add `-AsPage` to receive a single page object and use its `NextPageParameters` to resume.

```powershell
$page = Search-PurviewActivityExplorer -AsPage
$page.Records
while ($page.HasMorePages) {
    $next = $page.NextPageParameters
    $page = Search-PurviewActivityExplorer @next
    $page.Records
}
```

The next-page parameters carry the resolved tenant, UTC time window, page size, and opaque watermark. The initial call defaults the end to the current UTC time and the start to one day before that end. Splatting the parameters reuses those same times on later calls. Manual callers can still pass `-WaterMark` with the original tenant, window, and page size.

The Activity Explorer response uses the Boolean `LastPage` to signal termination. A terminal response can still contain a nonempty `WaterMark`. The page object sets `HasMorePages` to false and clears `NextPageParameters` when `LastPage` is true.

Use only the cursor captured from a successful nonterminal response to the same query. If a resume throws, keep the last successful page and its continuation parameters. Microsoft documents the same `LastPage` check for the separate Security & Compliance PowerShell cmdlet `Export-ActivityExplorerData`. Its documented 120-second `PageCookie` lifetime applies to that cmdlet. The portal watermark lifetime remains unknown. [Microsoft Learn](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/export-activityexplorerdata?view=exchange-ps#-pagecookie)

### Activity Explorer paging diagnostics

Run the synthetic cases from the repository root with PowerShell 7.6.6 and Pester 6.2.0. The request and header builder are mocked for these cases, so the run requires no portal connection.

```powershell
Import-Module ./PurviewInternals/PurviewInternals.psd1 -Force
Import-Module Pester -RequiredVersion 6.2.0
$config = [PesterConfiguration]::Default
$config.Run.Path = './tests/functions/Get-PurviewCmdlets.Tests.ps1'
$config.Filter.FullName = '*Activity Explorer*'
$config.Output.Verbosity = 'Normal'
$config.Run.Exit = $true
Invoke-Pester -Configuration $config
```

The initial mock checks POST to `/apiproxy/di/search/LabelAnalyticsActivityData` with a synthetic tenant, UTC range, `StoreType=DataInsightsKusto`, the AnalyticsSettings referer and client header inputs, the Activity/Any filter, CreationTime descending sort, page size, and an empty watermark. The second request must preserve the query and send the exact synthetic cursor returned by page one. The cases also cover terminal pages with a nonempty watermark or no records, failures before and after a successful page, and malformed envelopes.

#### Recorded Windows observations

The controlled native browser run used the verified owner and tenant and UTC window `2026-11-27T09:00:00.000Z` through `2026-11-29T08:59:59.999Z`. Native Refresh returned HTTP 200 and 10 records at page size 100. At page size five, the first POST returned HTTP 200, five of ten records, and `LastPage=false`. Reusing its exact watermark returned HTTP 200, five of ten records, and `LastPage=true`. Both responses had nonempty watermarks. Each page contained five unique record identities and full-record fingerprints, with zero overlap across pages. [Issue #2](https://github.com/MSCloudInternals/PurviewInternals/issues/2)

The public `-AsPage` call at `89c2ae9` used the same window and page size five. Identity verification passed. The first dispatch sent an empty watermark and a 283-byte UTF-8 JSON body with the expected parsed filter and sort. The session held route-scoped cookies and the XSRF header matched the decoded scoped XSRF cookie. The response was HTTP 400 over HTTP/1.1 with `text/html` on the original route. The command yielded no page or continuation. The guarded `-UseBrowserContext` candidate at `4648516` also received HTTP 400 on page one.

In bounded controls, the native path still returned HTTP 200 when given the module referer and both client headers together, when given the generated compact JSON bytes, and in a separate control with percent-encoded timestamp colons. The JSON-byte control regenerated browser tracing fields and had different cookies. The URI control preserved body bytes, Cookie and Referer, with regenerated tracing fields. Adding Origin alone to the older deployed module request still returned HTTP 400. The published candidate also returned HTTP 400 `text/html` after negotiating HTTP/2. The first-dispatch failure remains unexplained.

#### Fleet-only live gate

Live qualification remains open for an explicitly approved Fleet operator, on the approved Fleet host and tenant with a clean checkout at the exact public PR SHA and a dedicated profile. Verify the Windows account and expected tenant independently and require verified portal and Graph identities before dispatch. Use one bounded native Refresh to confirm six to ten matching synthetic records in a fixed UTC window before dispatching any public request. Then use the same window for one stock public `-AsPage` read at page size five. Require a successful first public page with records and continuation, then make one second public call using that exact continuation. Qualify only if both public requests return HTTP 200 JSON, both pages contain records with distinct identities within and across pages, and page two reports terminal with no continuation. Stop on a mismatch, failure, or unusable page.

Record the candidate SHA, verification booleans, method and route shape, status, media type, protocol, record counts, overlap count, and `LastPage` and watermark-presence facts. Keep tenant and account identifiers, cursor values, cookies, tokens, correlation values, request and response bodies, activity records, and exception objects out of the shared receipt.

If the native control succeeds and the same-shape public page-one request still returns HTTP 400, retain the dispatch UTC and request ID privately for Microsoft support correlation. Report only the sanitized failure reason on the public issue.

## Tests

Run the focused and full offline suites in separate PowerShell processes. Both suites use Pester 6.2.0 locally and in CI.

```powershell
pwsh -NoProfile -File ./tests/pester.ps1 -Focused -Output Normal
pwsh -NoProfile -File ./tests/pester.ps1 -Output Normal
```

Both runs print the executable, PowerShell version, loaded Pester version, and test counts. The offline fixtures require loopback sockets.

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
