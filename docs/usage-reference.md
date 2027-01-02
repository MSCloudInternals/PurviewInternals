# PurviewInternals usage reference

Start with the [project README](../README.md) for installation and a first connection. This page covers session behavior, advanced examples, route qualification, and contributor workflows.

Version 0.2.0 introduces [audit job lookup](#look-up-an-existing-audit-search-job), [event metadata](#read-events-from-a-completed-audit-search), [bounded Activity Explorer reports](#activity-explorer-paging) and [DLP policy status](#check-dlp-policy-status).

Version 0.3.0 added commands and options to check [configured retention locations](#sensitivity-labels-and-retention), inspect [DLP diagnostics](#check-dlp-policy-diagnostics), [verify rules by policy GUID](#verify-rules-for-one-dlp-policy), review [auto-label status](#auto-sensitivity-labeling) and list [endpoint DLP network share groups](#endpoint-dlp-network-share-groups).

## Usage

For proxy requests through `Invoke-PurviewRestMethod`, an explicit `-TenantId` supplies the default `tenantid` and `x-tid` headers. DI proxy requests also use that value to add a missing `tenantid` query parameter. Headers supplied through `-Headers` take precedence for the corresponding header.

For JSON requests, `Invoke-PurviewRestMethod` rejects object bodies that exceed the serialization depth of 20 before sending a request. For deeper structures, serialize the body explicitly with `ConvertTo-Json -Depth` and inspect the resulting string before passing it to `-Body`.

When displayed on their own, access token, package descriptor, audit page, and audit summary objects use views that show selected metadata. Their full properties remain available to scripts. PowerShell can choose a different view for mixed output. Select only the fields you intend to share before combining, exporting, or serializing these objects.

Use `-WhatIf` to preview a tenant change. `New-PurviewAdaptiveScope` makes no service request during the preview and returns no scope. `Set-PurviewDlpAlertAggregationSetting` reads the current settings to prepare its preview. If you add `-PassThru` to that preview, it returns the current settings. File quarantine also reads current settings during a preview. After a write, its `-PassThru` output comes from readback that confirms the requested settings.

If an admin write reports `PurviewAdminCommandOutcomeUnknown`, check the affected object or job in the Purview portal or with the matching `Get-Purview*` cmdlet before retrying. Use the client request ID in the error to correlate logs when available. The helper stops after an ambiguous failure and leaves the retry decision to the operator.

Use the emitted outcome error for incident triage. The write helper handles ordinary non-success HTTP statuses directly, including redirects stopped at the redirect limit. PowerShell's automatic `$Error` history can still retain details from terminating transport or parser failures, including rejected HTTPS-to-HTTP redirects. Review that history before sharing it. The module turns off `Invoke-WebRequest` debug output for admin writes, audit continuation requests, and session refresh. A failed session refresh emits `PurviewConnectionRefreshFailed` with reconnect guidance. Underlying refresh errors can still remain in PowerShell history. External tracing and diagnostics can still capture sensitive data.

A page request can report `PurviewPageRequestFailed`. In a `catch` block, read the dispatch time and any available HTTP metadata from the exception. The error carries only the names of recognized correlation headers.

```powershell
try {
    Search-PurviewActivityExplorer -ErrorAction Stop
}
catch {
    if (($_.FullyQualifiedErrorId -split ',')[0] -ne 'PurviewPageRequestFailed') {
        throw
    }

    $diagnostics = $_.Exception.Data
    [pscustomobject]@{
        DispatchUtc                    = $diagnostics['DispatchUtc']
        StatusCode                     = $diagnostics['StatusCode']
        ResponseMediaType              = $diagnostics['ResponseMediaType']
        ResponseCorrelationHeaderNames = $diagnostics['ResponseCorrelationHeaderNames']
    }
}
```

When the request fails before a response arrives, the page error can contain only the dispatch time. PowerShell's error history and `-ErrorVariable` can also contain the underlying transport error. Share the selected fields above when reporting a page failure.

Admin writes use a fresh PowerShell web session to prevent inherited retries. The module carries forward cookies, headers, the proxy object, credentials, certificates, and the user agent. PowerShell keeps some custom session settings internal, including proxy bypass, TLS protocol, and connection timeout. Those settings can differ on the fresh session.

### Browser SSO and session reset

Use `Connect-PurviewPortalBySSO` or `Connect-PurviewPortal -SSO` to reuse a signed-in Purview-managed profile in headless Chromium. On Windows, the browser can also use OS sign-in when supported and configured. If the profile is cold or the account needs interaction, retry with `Connect-PurviewPortalBySSO -Visible`. Use a new empty dedicated directory with `-ProfilePath` or let the module choose its separate SsoProfile directory. Close other browsers using that directory first. On macOS, supply both `-BrowserPath` and `-ProfilePath`.

To target a tenant, add `-TenantId $expectedTenant` with a nonzero tenant GUID. Before publishing the connection, Purview uses the candidate session's portal-issued Graph token to check the single organization returned by Graph. An explicit tenant must match that organization. When omitted, the organization's ID becomes the connection tenant. The browser timeout defaults to 30 seconds for headless SSO, 180 seconds for visible SSO, and 300 seconds for ordinary Browser sign-in.

After connecting, compare the account and tenant in `Get-PurviewConnection` with independently known values. Check both verdicts from `Get-PurviewConnection -VerifyIdentity`. Stop if either is unknown or mismatched. The SSO connection reports `BrowserSsoVisible` or `BrowserSsoHeadless` as its `AuthFlow` and `BrowserCookies` as its source. `Get-PurviewConnection -Status` reports whether the browser profile was retained.

`Connect-PurviewPortal -ResetWebSession` validates a separate session using the active Purview root sign-in and XSRF cookies. On success it replaces the connection and clears retained browser access without deleting the profile. It reports `ResetWebSession` and `WebSession`. Repeat the account, tenant and identity checks after reset. A superseding connection or disconnect cancels pending publication.

### Browser lifecycle

`-TimeoutSeconds` is a single monotonic budget for browser setup, launch, local DevTools calls, sign-in polling, and any startup recovery. An empty poll remains pending. Explicit cancellation ends the attempt. A refused connection from the previously reached DevTools endpoint also ends the attempt and reports that the endpoint became unavailable. Recovery uses only time left in the original budget.

Browser launch and profile operations are synchronous OS calls. Their elapsed time counts toward the deadline. If one returns after expiry, the module goes straight to cleanup. Browser DevTools and process-exit waits during authentication cleanup use the remaining sign-in time. Portal connection validation follows browser sign-in. The module reports fixed phases, outcomes, and elapsed time. PowerShell error history and external traces can still retain details from underlying failures.

On Linux, `Connect-PurviewPortal` looks in conventional system directories for Microsoft Edge, Google Chrome, Brave, or Chromium. Automatic discovery requires root-owned executable and directory paths that other users cannot write to, including along packaged symbolic links. For a custom installation you trust, specify `-BrowserPath`. The dedicated default profile is `$HOME/.config/PurviewInternals/BrowserProfile`. The module creates missing directories with owner-only permissions and verifies the effective user's ownership, private access at the user-data directory, and no group or other write access on the surrounding directories. It rejects symbolic links below the home directory. Linux automatic checks use the system `id`, `stat`, and `readlink` utilities. If the default profile cannot be verified, use `-PrivateSession` or select a new dedicated `-ProfilePath`. On Windows, the default remains `%LOCALAPPDATA%\PurviewInternals\BrowserProfile`. Use `-BrowserPath` to select an executable and `-ProfilePath` to select a different dedicated directory. Use the same browser when reusing a profile.

Run `Connect-PurviewPortal` again with the same browser and profile to reuse sign-in state that the browser still holds. The browser can prompt again. The Windows Edge receipt records automatic sign-in with fresh and retained profiles. The Parrot Edge receipt records reuse of an operator-prepared profile. [Windows end-to-end read pair](../build/purview-track-a-qualification.md#windows-end-to-end-read-pair), [Parrot warm profile run](../build/purview-browser-qualification.md#recorded-parrot-warm-profile-run)

If the sign-in page offers a passkey, select and approve it through the normal browser or OS prompt. Native passkey completion and cancellation in the Purview flow remain to be qualified. [Passkey qualification plan](../build/purview-browser-qualification.md#passkey-and-profile-reuse-qualification)

`-ResetProfile` now stops before accessing any profile because the module lacks a persistent ownership record. For a fresh temporary profile, remove `-ResetProfile` and use `-PrivateSession`. For a fresh persistent profile, omit `-ResetProfile` and use `-ProfilePath` with a new absolute directory dedicated to PurviewInternals. Keep the old directory intact.

`Get-PurviewConnection` reports `HasRetainedBrowserProfile` when Browser sign-in kept a profile and recorded fixed absolute paths for the profile and browser. `-PrivateSession` and temporary startup recovery leave `BrowserProfilePath` empty. The PowerShell web session from that sign-in remains usable. Manual and WebSession connections have no retained browser capability. An internal browser-context request that uses the active connection requires the recorded profile and executable to still exist. If it is unavailable, reconnect using a dedicated absolute `-ProfilePath` without `-PrivateSession`. A false `HasRetainedBrowserProfile` means the module offers no browser profile for reuse by the active connection. It does not establish that a profile was deleted.

`-PrivateSession` takes precedence over `-ProfilePath` and starts with a temporary profile. After a browser launch attempt, a temporary profile may remain on disk and contain sensitive local browser state. Follow the [temporary-profile cleanup guidance](../build/purview-browser-qualification.md#temporary-profile-cleanup) before removing a directory.

Confirm the signed-in account and selected organization in the Purview portal before using a connection for a specific tenant. While a connection is active, `Connect-PurviewPortal -WebSession` and `Set-PurviewConnectionSettings -WebSession` require an independent cookie container for session priming and validation. Use a separate session for those operations, or run `Disconnect-PurviewPortal` before reconnecting with the same session. `-SkipValidation` can reuse the active container when both required cookies are already present at the root path on the Purview host.

During reconnect, an explicit `-TenantId` supplies the tenant routing headers for priming and validation. Omitting it leaves those headers unset for these requests. Purview copies the candidate's other session headers into a separate dictionary before either request and preserves the original dictionary's comparer. A successful reconnect keeps the detached dictionary and any request headers PowerShell added to it. A failed reconnect restores the original candidate dictionary. Other sessions that shared the original dictionary keep their headers. Account and resource-tenant verification require independent evidence.

Use `Get-Help Connect-PurviewPortal -Full` for connection options and examples. Run `Get-PurviewConnection -VerifyIdentity` after normal connection validation to corroborate the account and active resource tenant through the exact portal session. Compare them with the expected account and approved resource tenant for the task, including when the browser signs in automatically. The cmdlet compares the Compliance Manager principal with Graph `/me` and checks the tenant route against Graph `/organization`, using a portal-issued token. The verification result contains the two verdicts and local connection flags. `Get-PurviewConnection -Status` returns cached verdicts without sending requests when the sign-in cookie fingerprint matches and the other current-session checks pass. It reports both verdicts as `Unknown` while the fingerprint differs and leaves the cached evidence in place. A refresh, connection replacement, or disconnect clears the cached evidence, and a workload-specific tenant override needs separate verification. For a supervised Parrot sign-in, follow the [browser qualification handoff](../build/purview-browser-qualification.md).

Stop before sending workload requests if either verification verdict is `Unknown` or `Mismatch`, or if `Connected` is false. The verdicts corroborate the active session. Use the account and organization displayed in the portal to confirm they match the intended operator and tenant. The README connection example shows the verdict check in PowerShell.

Connection commands return a snapshot of the metadata. If the connection is refreshed, run `Get-PurviewConnection` again for current values. Editing the returned snapshot has no effect on account or tenant routing.

When optional tenant discovery leaves the tenant ID unavailable, automatic refresh for that reason waits five minutes while the current connection and sign-in match the attempt. Missing required session state, including XSRF on requests that require it, still triggers an immediate refresh attempt. Run `Update-PurviewConnectionSettings` to refresh explicitly at any time.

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
New-PurviewAdaptiveScope -Name 'Pilot Users' -RawQuery "Department -eq 'Research'" -WhatIf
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
Get-PurviewRetentionRule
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
Get-PurviewEndpointDlpMachineStatusHistory -LookingBackInDays 7 -LastPolicyUpdateTime '2026-10-29T00:00:00Z'
Get-PurviewDevice -ActiveOnly -OsPlatform Windows11 -MaxPages 5
$onboarding = Get-PurviewDevicePackage
$offboarding = Get-PurviewDevicePackage -PackageType Offboarding
$onboarding, $offboarding | Select-Object PackageType, GeneratedAt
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
Set-PurviewDlpAlertAggregationSetting -Enabled $true -WhatIf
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
Get-PurviewEndpointDlpNetworkShareGroup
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
# RestrictionMode applies to all existing domains as well as the new domain.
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

## Adaptive scopes, information barriers, and alert policies

```powershell
Set-PurviewAdaptiveScope -Identity 'Pilot Users' -RawQuery "Department -eq 'Research'" -Description 'Research pilot' -WhatIf
Set-PurviewInformationBarrierSegment -Identity 'Research' -UserGroupFilter "Department -eq 'Research'" -WhatIf
Set-PurviewInformationBarrierPolicy -Identity 'Research-HR' -SegmentsBlocked 'HumanResources' -WhatIf

New-PurviewAlertPolicy -Name 'File Deletion Pilot' -Operation 'FileDeleted' -Severity Medium -WhatIf
Get-PurviewAlertPolicy -Name 'File Deletion Pilot' |
    Set-PurviewAlertPolicy -Severity High -NotifyUser 'alerts@contoso.com' -PassThru -WhatIf
Remove-PurviewAlertPolicy -Identity 'File Deletion Pilot' -WhatIf
```

## Sensitivity labels and retention

For Exchange, supply one literal mailbox address with a dotted domain, without a display name. For SharePoint and OneDrive, supply an absolute HTTPS site URL with a dotted DNS host and no credentials, query or fragment. Encode spaces in site paths as `%20`. All three workloads also accept a nonzero GUID. Wildcards and literal whitespace are rejected before any reads. The lookup checks syntax only and cannot confirm that the mailbox or site exists.

```powershell
Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Exchange |
    Select-Object Name, PolicyIdentity, Assessment
Get-PurviewRetentionPolicy -Location 'https://contoso.sharepoint.com/sites/Finance' -Workload SharePoint
Get-PurviewRetentionPolicy -Location 'https://contoso-my.sharepoint.com/personal/alex_contoso_com' -Workload OneDrive
```

In 0.3.1, each result has the PowerShell type name `PurviewPortal.RetentionPolicyLocationAssessment`. The lookup validates the full inventory and reads distribution details once per policy. It stops before detail reads if there are more than 100 policies. Inventory and detail reads require HTTP 200. The lookup rejects partial result codes (including `0206` and `+206`), partial statuses and continuation markers on either the envelope or a policy row. If the inventory supplies a stable policy ID, the detail must confirm a stable ID. For name-only entries, the lookup compares names case-insensitively and uses `DisplayName` when `Name` is absent or blank on either side. An incomplete inventory, failed read, inconsistent identity or connection change stops the lookup without emitting partial results. Use `-TenantId` to select a tenant. Use `-Raw` separately to inspect the original list response.

| Assessment | Meaning for the selected workload |
|---|---|
| `Excluded` | An explicit exception matches the location, even if an inclusion also matches. |
| `IncludedExplicitly` | A binding matches the location directly. |
| `IncludedByAll` | An `All` binding covers the workload and no exception matches. |
| `NotIncluded` | The reported static bindings are empty or contain only comparable nonmatches. |
| `Unknown` | A required collection is missing or the lookup cannot resolve a binding. |
| `Unsupported` | The policy uses adaptive scope. The lookup cannot evaluate membership. |

In the 0.4.0 development build, add `-IncludePolicyStatus` to the location lookup to see the policy's reported state alongside each assessment.

```powershell
Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Exchange -IncludePolicyStatus |
    Select-Object Name, Assessment, Enabled, DistributionStatus, DistributionSyncStatus
```

The three extra fields come from the same detail read. Missing or null values stay null. A supplied `Enabled` must be a Boolean and each supplied status must be nonblank text without control characters or line separators. An invalid value stops the entire lookup before it emits any rows. The fields describe the policy as a whole. A mailbox can be excluded even when distribution succeeds. [One Exchange comparison](portal-coverage.md#retention-policy-location-and-status) showed separate distribution and sync states.

Matching compares strings, `Name` and `ImmutableIdentity` case-insensitively. For SharePoint and OneDrive inclusions and exceptions, trailing slashes and the default HTTPS port `443` do not affect matching. Other ports remain distinct. The returned `Location` preserves your original input. The lookup does not expand groups, resolve aliases or evaluate policy activation, rules or effective enforcement.

| Resource | List | Create | Update | Remove |
| --- | --- | --- | --- | --- |
| Sensitivity label | `Get-PurviewSensitivityLabel` | `New-PurviewSensitivityLabel` | `Set-PurviewSensitivityLabel` | `Remove-PurviewSensitivityLabel` |
| Sensitivity label policy | `Get-PurviewSensitivityLabelPolicy` | `New-PurviewSensitivityLabelPolicy` | `Set-PurviewSensitivityLabelPolicy` | `Remove-PurviewSensitivityLabelPolicy` |
| Retention label | `Get-PurviewRetentionLabel` | `New-PurviewRetentionLabel` | `Set-PurviewRetentionLabel` | `Remove-PurviewRetentionLabel` |
| Retention policy | `Get-PurviewRetentionPolicy` | `New-PurviewRetentionPolicy` | `Set-PurviewRetentionPolicy` | `Remove-PurviewRetentionPolicy` |
| Retention rule | `Get-PurviewRetentionRule` | `New-PurviewRetentionRule` | `Set-PurviewRetentionRule` | `Remove-PurviewRetentionRule` |

Use `-WhatIf` to preview writes without sending a request. Writes prompt for confirmation by default. Setters and removers accept a name or identifier with `-Identity`, or records individually through the pipeline. Each setter requires at least one update. Create and update commands accept `-AdditionalParameters` for service fields beyond the typed parameters and `-PassThru` to return a record verified by readback.

Retention durations accept a day count or `Unlimited`. A retention rule requires its parent policy when created. `Get-PurviewRetentionRule` streams records and applies exact, case-insensitive matching for `-Identity` and `-Policy`. Use `-Raw` by itself to return the service envelope.

```powershell
New-PurviewSensitivityLabel -Name 'Pilot label' -DisplayName 'Pilot label' -WhatIf
New-PurviewSensitivityLabelPolicy -Name 'Pilot publishing' -Labels 'Pilot label' -WhatIf
New-PurviewRetentionLabel -Name 'Keep one year' -RetentionDuration 365 -RetentionAction Keep -WhatIf
New-PurviewRetentionPolicy -Name 'Pilot retention' -Enabled $false -WhatIf
New-PurviewRetentionRule -Name 'Pilot rule' -Policy 'Pilot retention' -RetentionDuration 365 -RetentionComplianceAction Keep -WhatIf
Get-PurviewRetentionRule -Policy 'Pilot retention' -Identity 'Pilot rule' |
    Set-PurviewRetentionRule -RetentionDuration 730 -PassThru -WhatIf
Remove-PurviewRetentionRule -Identity 'Pilot rule' -WhatIf
```

Use `-Identity` with a name or ID, or pipe records individually to the update and remove cmdlets. `-InputObject` also accepts a response envelope containing records under `ResultData` or `value`. Supply at least one field to update. An information barrier policy accepts either `-SegmentsAllowed` or `-SegmentsBlocked` in a single update. Alert policies default to the `Others` category on creation.

Use `-AdditionalParameters` with create and update cmdlets to pass service fields that lack a typed parameter. For example, an adaptive scope description uses the typed `-Description` parameter, which maps to the service's `Comment` field.

These six cmdlets require confirmation by default. `-WhatIf` previews the action without contacting Purview. Use `-PassThru` on create or update to return the record after the cmdlet verifies a unique match. If verification fails, check the existing record in Purview before retrying the write.

## Auto-sensitivity labeling

| Resource | List | Create | Update | Remove |
| --- | --- | --- | --- | --- |
| Policy | `Get-PurviewAutoSensitivityLabelPolicy` | `New-PurviewAutoSensitivityLabelPolicy` | `Set-PurviewAutoSensitivityLabelPolicy` | `Remove-PurviewAutoSensitivityLabelPolicy` |
| Rule | `Get-PurviewAutoSensitivityLabelRule` | `New-PurviewAutoSensitivityLabelRule` | `Set-PurviewAutoSensitivityLabelRule` | `Remove-PurviewAutoSensitivityLabelRule` |

```powershell
Get-PurviewAutoSensitivityLabelPolicy -Status
Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot' -TenantId $tenantId
```

Each `PurviewPortal.AutoSensitivityLabelPolicyStatus` identifies the policy by `Name` and `Guid`. It reports `Mode`, `Enabled`, `DistributionStatus`, `DistributionSyncStatus`, `TestModeStatus`, `TestModeVerdict`, `LastSimulationCompletionDate` and `LastSimulationPolicyVersion` when supplied. The counters are `ItemsMatchedDuringTestMode`, `PendingItemsCount`, `CompletedItemsCount`, `FailedItemsCount` and `CompletedItemsCountInInterval`. A policy can be enabled in test mode with unknown sync status and zero counters.

Use `-Identity` alone for matching inventory records. In 0.3.1, both inventory and status lookups accept GUIDs with or without braces. Neither `-Status` nor `-Identity` can be combined with `-Raw`. See [aggregate report validation](#aggregate-report-validation) for both policy views.

In 0.4.0 development, use `-AdminDetail` to check one policy when inventory leaves the test status unknown. Choose an assigned policy GUID from the inventory.

```powershell
$policy = Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot'
if (@($policy).Count -eq 1) {
    Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $policy.Guid |
        Select-Object Name, TestModeStatus, TestModeVerdict, ItemsMatchedDuringTestMode, DistributionStatus
}
```

The command makes one Admin request with [IncludeTestModeResults](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-autosensitivitylabelpolicy#-includetestmoderesults) and `DistributionDetail` enabled. It returns the same aggregate fields as `-Status`. It omits individual matches and treats the policy’s raw `DistributionResults` as opaque. A reported `DistributionStatus` of `Error` describes the policy and can appear in a successful read. Use it separately from `-Raw` and `-Status`. An explicit null test status means unknown. A missing test status field, a missing or blank distribution status, an envelope warning, an incomplete response or a conflicting policy ID stops the read. In the [lab comparison](portal-coverage.md#auto-label-test-mode), both an expired test and a completed test reported zero matches.

To check one site in 0.4.0 development, supply its literal HTTPS URL with the policy GUID. The comparison uses the bindings already in the response. It neither sends the supplied URL nor opens the site.

```powershell
Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $policy.Guid -SharePointSite 'https://contoso.sharepoint.com/sites/pilot' |
    Select-Object Name, SharePointScope, TestModeStatus, DistributionStatus
```

`SharePointScope` follows the [same matching rules as DLP](#check-a-sharepoint-site-against-one-dlp-policy). An explicit exception wins. Missing binding evidence can yield `Unknown`, and adaptive scope can yield `Unsupported`. Distribution status describes the policy as a whole. An included site and a policy error together cannot establish a failure at that site.

Create a policy with `-Name` and `-ApplySensitivityLabel`. Use `-Mode` with `TestWithoutNotifications`, `TestWithNotifications`, `Enable`, or `Disable`. Policy creation accepts Exchange, SharePoint, and OneDrive locations. Use the corresponding `Add` and `Remove` location parameters to change the policy scope.

A rule requires `-Name` and `-Policy` at creation. Supply `-ContentContainsSensitiveInformation` as JSON text or a structured object or array. The rule getter streams records and supports exact case-insensitive filtering by `-Identity` and `-Policy`. Call it with `-Raw` alone to retrieve the response envelope or top-level JSON array.

Policy and rule setters and removers accept an identity or pipeline records. All six write commands support `-WhatIf` and `-Confirm`. Creates and updates optionally return the verified record with `-PassThru`.

```powershell
New-PurviewAutoSensitivityLabelPolicy -Name 'Pilot' -ApplySensitivityLabel 'Confidential' -Mode TestWithoutNotifications -ExchangeLocation 'pilot@contoso.com' -WhatIf
Set-PurviewAutoSensitivityLabelPolicy -Identity 'Pilot' -Mode TestWithNotifications -WhatIf
New-PurviewAutoSensitivityLabelRule -Name 'Pilot rule' -Policy 'Pilot' -Workload Exchange -WhatIf
Get-PurviewAutoSensitivityLabelRule -Policy 'Pilot' -Identity 'Pilot rule' |
    Set-PurviewAutoSensitivityLabelRule -Disabled $true -PassThru -WhatIf
Remove-PurviewAutoSensitivityLabelRule -Identity 'Pilot rule' -WhatIf
Remove-PurviewAutoSensitivityLabelPolicy -Identity 'Pilot' -WhatIf
```

## Records Management file plan properties

- `Get-PurviewFilePlanPropertyAuthority`
- `Get-PurviewFilePlanPropertyCategory`
- `Get-PurviewFilePlanPropertyCitation`
- `Get-PurviewFilePlanPropertyDepartment`
- `Get-PurviewFilePlanPropertyReferenceId`
- `Get-PurviewFilePlanPropertySubCategory`

Each getter streams records. Use `-Identity` for an exact case-insensitive match on `Name`, `DisplayName`, `UnrestrictedName`, `Identity`, `Guid`, or `ImmutableId`. Use `-Raw` without `-Identity` to retrieve the response envelope or top-level JSON array. Both file plan and auto-sensitivity cmdlets accept `-TenantId` to override the request tenant.

```powershell
Get-PurviewFilePlanPropertyDepartment -Identity 'Finance'
Get-PurviewFilePlanPropertyReferenceId -Raw
```

## DLP compliance policies and rules

DataInsights getters stream records by default. Use `-Raw` to inspect the portal response envelope. The DLP policy and rule getters accept `-Identity` (alias `-Name`) for a case-insensitive exact match on name or ID. `Get-PurviewDlpComplianceRule -Policy` matches the owning policy fields returned by the portal. Supply the policy ID when the rule records expose the ID alone. Run the getters with `-Raw` separately from `-Identity` or `-Policy`.

```powershell
Get-PurviewDlpCompliancePolicy -Summary
Get-PurviewDlpCompliancePolicy -Identity 'Devices Pilot'
Get-PurviewDlpCompliancePolicy -Raw
Get-PurviewDlpComplianceRule -Policy '55555555-5555-5555-5555-555555555555'
Get-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule'
```

### Verify rules for one DLP policy

`-Policy` is a local filter and can miss rules when the inventory has blank parent fields or an all-zero policy GUID. Use the policy's assigned `Guid` with `-ScopedPolicyGuid` to perform two reads in the same portal session and tenant.

```powershell
$policyGuid = '55555555-5555-5555-5555-555555555555'
Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policyGuid
Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policyGuid -Identity 'Devices Pilot Rule'
```

Both reads require HTTP 200 before decoding. HTTP 206 (Partial Content) stops the command without output even when the body appears complete. Timestamp-shaped inventory names remain literal strings for output and exact matching.

The scoped Admin API read must return the requested parent for every rule. The command matches each rule GUID to one inventory record and returns `PurviewPortal.DlpComplianceRuleRelationship` objects containing only inventory `Name`, rule `Guid` and verified `Policy`. Both identifiers are GUIDs. Incomplete responses, conflicting identifiers or ambiguous matches stop the command before any output. An empty scoped list returns no rows.

Optional `-Identity` (aliases `-Name`, `-RuleId`, `-Guid`) matches scalar string or GUID inventory identifiers and names exactly, ignoring case. Rule GUIDs match with or without braces. Use `-Raw` and `-Policy` separately from `-ScopedPolicyGuid`.

### Map DLP rules to policies

**Planned for 0.4.0.** In the [development checkout](../README.md#from-github), use the map to trace a rule GUID back to its policy even when the rule inventory has a blank or zero parent ID. Save one snapshot and filter it locally.

```powershell
$map = @(Get-PurviewDlpPolicyMap)
$ruleGuid = [guid]'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
$map | Where-Object RuleGuid -EQ $ruleGuid
$map | Where-Object Relationship -NE Verified
$map | Where-Object FailedLocations -GT 0 | Sort-Object PolicyGuid -Unique
```

Each `PurviewPortal.DlpPolicyMapEntry` includes `Relationship`, `PolicyName`, `PolicyGuid`, `RuleName`, `RuleGuid`, `Mode`, `DistributionStatus`, `DistributionSyncStatus` and `FailedLocations`. Missing fields are null.

| Relationship | What the reads established |
| --- | --- |
| Verified | A scoped rule identified this policy as its parent and matched one inventory rule by GUID. |
| NoRulesReturned | The policy scope returned an empty list. Rule fields are null. |
| Unresolved | The inventory rule had no scoped match. Policy fields are null. The rule may still have a parent. |

Use `-IncludeRuleImmutableId` to compare the [configured alert policy references](portal-coverage.md#dlp-rule-and-alert-policy-identifiers) with the scoped rules. It adds a GUID called `RuleImmutableId` to verified rows and a null value to the other rows. This uses the existing scoped responses. Each scoped rule must supply a valid, unique immutable ID. Invalid or conflicting inventory IDs stop the whole map, including a duplicate claimed by an unresolved rule. The inventory can omit this field or return an unassigned zero GUID.

```powershell
$map = @(Get-PurviewDlpPolicyMap -IncludeRuleImmutableId)
foreach ($alertPolicy in Get-PurviewAlertPolicy) {
    if ($alertPolicy.DlpRuleId) {
        $match = $map | Where-Object RuleImmutableId -EQ $alertPolicy.DlpRuleId
        [pscustomobject]@{
            AlertPolicy = $alertPolicy.Name
            DlpRuleId   = $alertPolicy.DlpRuleId
            RuleGuid    = if ($null -ne $match) { $match.RuleGuid }
            PolicyGuid  = if ($null -ne $match) { $match.PolicyGuid }
        }
    }
}
```

`Get-PurviewAlertPolicy` reads the top-level `DlpRuleId` in the returned `ExternalScenarioData` JSON string. Missing or invalid GUIDs, nested-only references and malformed or duplicate JSON fields leave the reference null. The policy and its original `Raw` record remain available.

Use `Get-PurviewDlpPolicyMap -WithAlertPolicyId` to check the link from a scoped rule back to an alert policy. Compare the resulting `AlertPolicyId` with the alert policy's `Raw.Guid`. To check both directions in the same map, also specify `-IncludeRuleImmutableId`. If the two directions disagree, keep the association unresolved.

The switch reads the scoped rule's `ProtectionAlertId` dependency without additional requests. An empty dependency array, an empty policy scope or an unresolved inventory row gives a null `AlertPolicyId`. A missing or malformed dependency array, multiple entries, an unexpected dependency type, an invalid or unassigned GUID or a repeated alert policy GUID stops the map before any rows are emitted.

Keep unmatched references for investigation. A match describes current configuration only. It cannot establish which rule generated a historical alert.

The command reads policy status once, checks each policy scope, then reads rule inventory once. The default limit is 25 policies. Use `-MaxPolicies` from 1 to 100 to set the request budget. Exceeding the limit stops the command before any rule reads. For one known policy use `Get-PurviewDlpComplianceRule -ScopedPolicyGuid`.

The reads occur sequentially. The command stops before output if a response is incomplete, the connection changes, or a scoped rule has conflicting parents or no inventory match. Retry after policy edits settle. Distribution status describes the policy at read time and cannot prove enforcement or explain a historical alert on its own.

### Compare DLP rule state

In 0.4.0 development, add `-CompareRuleState` to compare the Boolean `Disabled` fields from the scoped Admin read and the lightweight inventory. The map uses its existing requests. This example selects disagreements where both values were supplied.

```powershell
Get-PurviewDlpPolicyMap -CompareRuleState |
    Where-Object {
        $null -ne $_.ScopedDisabled -and $null -ne $_.InventoryDisabled -and
        $_.ScopedDisabled -ne $_.InventoryDisabled
    } |
    Select-Object PolicyGuid, RuleGuid, Mode, ScopedDisabled, InventoryDisabled
```

Missing or null flags remain null. An unresolved inventory row can supply only `InventoryDisabled`. An empty policy scope has neither flag. A non-Boolean value stops the requested comparison before any output. `Verified` still describes the rule’s parent relationship.

In one lab check, both the scoped Admin read and a separate lookup by rule name reported `Disabled = true`. Inventory reported `false` for the same GUID. The parent policy was disabled. These sequential reads establish neither the reason for the difference nor effective enforcement.

### Check DLP policy status

```powershell
Get-PurviewDlpCompliancePolicy -Status |
    Format-Table Name, Mode, DistributionStatus, DistributionSyncStatus
Get-PurviewDlpCompliancePolicy -Status -Identity 'Devices Pilot' -TenantId $tenantId
```

`-Status` reads the full list once with the existing permissions. It cannot be combined with `-Summary` or `-Raw`. The short form `-S` still selects `-Summary`. `-Identity` uses a case-insensitive exact match against `Name`, `DisplayName`, `Guid`, `PolicyId`, `ImmutableId`, `Id`, `Identity` or `ExchangeObjectId` before projection. GUIDs also match with or without braces. For a default inventory lookup without `-Status` or `-WithDiagnostics`, use the GUID without braces. Each `PurviewPortal.DlpCompliancePolicyStatus` has the following fields.

- `Name` and `Guid` identify the policy. Every row requires a nonblank string name and a valid, assigned GUID. An invalid row stops the entire report.
- `Mode`, `DistributionStatus`, `DistributionSyncStatus` and `SimulationStatus` preserve separate service values. After policy removal, `Mode` may report `PendingDeletion`. `DistributionStatus` can remain `Pending` while `DistributionSyncStatus` is `Success` and the portal shows **Sync completed**.
- `ExpectedLocations`, `CompletedLocations` and `FailedLocations` are nonnegative integer counts when reported. Missing or null counts and states remain null. Integer zero is a reported count. Floating-point values such as `0.0` are invalid.

The command checks the full collection before filtering, even for an empty result. If present, `HasMorePages` must be Boolean `false`. A nonblank `@odata.nextLink` or a non-string value other than null stops the report before any output. Each supplied `RecordCount` or `TotalResultCount` must be an integer equal to the number of rows or `-1` for unknown. A missing count is allowed. An explicit null count is invalid.

An empty array is valid. An explicit null `ResultData` is valid only with `ResultCode` 204, consistent paging and counts, and no service errors. A null `value` is always invalid, even with 204. The status view also rejects missing responses, missing collections, single records outside an array, null rows and responses indicating more pages.

Neither sync success nor location counts establish deployment or enforcement. The report omits location details, error metadata and the raw response.

### Check DLP policy diagnostics

```powershell
Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Devices Pilot'
```

Use `-WithDiagnostics` separately from `-Status`, `-Summary` and `-Raw`. Each `PurviewPortal.DlpCompliancePolicyDiagnostics` reports the status fields above when supplied, plus `IsSimulationPolicy`, `LastStatusUpdateTime`, `MatchedItemsCount` and `TotalItemsCount`. The existing `-Status` output keeps its nine fields.

`DistributionResultsAvailability` and `ErrorMetadataAvailability` distinguish `Absent` (missing property), `Null`, `Empty` (empty string, collection or object) and `Present` (other supplied value). Both `-Status` and `-WithDiagnostics` treat `DistributionResults` and `ErrorMetadata` directly on a policy row as opaque. Only `-WithDiagnostics` reports availability. An error message inside either payload does not invalidate the report. The report omits both payloads. Service errors on the envelope or elsewhere in a row, including nested errors, still stop the report. Populated results and errors remain unverified against the live service. Availability alone cannot establish a failure or success.

### Read one DLP policy by GUID

In the 0.4.0 development checkout, use `-AdminDetail` to check a specific inventory row against the Admin service. The example makes a separate detail request only when the name selects one policy.

```powershell
$policies = @(Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Devices Pilot')
if ($policies.Count -eq 1) {
    Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policies[0].Guid |
        Select-Object Name, DistributionStatus, DistributionSyncStatus, SimulationStatus, MatchedItemsCount, TotalItemsCount
}
```

The switch takes an assigned policy GUID and issues one Admin request. Use it separately from `-WithDiagnostics`, `-Status`, `-Summary` and `-Raw`. It returns the same diagnostics fields as `-WithDiagnostics` and omits match data. A warning, incomplete response, conflicting identifier or missing distribution state stops the read without falling back to inventory.

Keep the two observations separate. For [one expired simulation](portal-coverage.md#expired-dlp-simulation), inventory returned null item counts and detail returned zeros. Neither establishes a completed scan, effective enforcement or absence of matches.

### Check a SharePoint site against one DLP policy

In 0.4.0 development, add `-SharePointSite` to the [Admin detail read](#read-one-dlp-policy-by-guid). Supply an exact HTTPS site URL. The comparison runs locally without sending that URL or opening the site.

```powershell
Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy.Guid -SharePointSite 'https://contoso.sharepoint.com/sites/pilot' |
    Select-Object Name, Mode, SharePointScope, DistributionStatus, DistributionSyncStatus
```

`SharePointScope` compares the URL with the names in the SharePoint bindings, ignoring case and trailing slashes. An explicit exception gives `Excluded`. Static inclusion gives `IncludedExplicitly` or `IncludedByAll`. `NotIncluded` means no matching static inclusion was found in resolved bindings. A nonempty adaptive scope gives `Unsupported` unless an explicit exception matched. Incomplete binding evidence can give `Unknown`.

Lab comparisons covered all-site inclusion, explicit inclusion, a nonmatching site and an [explicit exception on a disabled DLP policy](portal-coverage.md#explicit-dlp-sharepoint-exclusion). Adaptive scope handling has only been tested with offline fixtures.

Check the policy mode separately. A disabled policy can still include a site in its configuration. The distribution fields describe the policy as a whole. This lookup cannot determine whether a file matched a rule, resolve alternate URLs or establish site-level enforcement.

### Compare SharePoint policy scope

In 0.4.0 development, use one literal site URL to compare DLP, auto-labeling and retention. Run the example in one connected session. It buffers the rows until all reads succeed. The retention reader calls its scope field `Assessment`, so the example gives it the same heading as the other two readers.

```powershell
$site = 'https://contoso.sharepoint.com/sites/pilot'
$dlp = @(Get-PurviewDlpCompliancePolicy -Status -ErrorAction Stop)
$auto = @(Get-PurviewAutoSensitivityLabelPolicy -Status -ErrorAction Stop)
if ($dlp.Count + $auto.Count -gt 12) { throw 'Select fewer policies with -Identity.' }

$reports = @(
    foreach ($policy in $dlp) {
        Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy.Guid -SharePointSite $site -ErrorAction Stop |
            Select-Object @{Name='Family'; Expression={'DLP'}}, Name, SharePointScope, DistributionStatus
    }
    foreach ($policy in $auto) {
        Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $policy.Guid -SharePointSite $site -ErrorAction Stop |
            Select-Object @{Name='Family'; Expression={'Auto-label'}}, Name, SharePointScope, DistributionStatus
    }
    Get-PurviewRetentionPolicy -Location $site -Workload SharePoint -IncludePolicyStatus -ErrorAction Stop |
        Select-Object @{Name='Family'; Expression={'Retention'}}, Name, @{Name='SharePointScope'; Expression={$_.Assessment}}, DistributionStatus
)
$reports
```

The example limits DLP and auto-labeling to 12 detail reads combined. To narrow either inventory, supply `-Identity` on its `-Status` call. Retention separately reads inventory and one detail per policy, up to 100 policies. The three inventories are sequential observations. Rerun the whole example if you change connections.

Check `SharePointScope` and `DistributionStatus` independently. In the [lab comparison](portal-coverage.md#sharepoint-policy-scope-comparison), two policies included the site through `All`. One reported a distribution error. The report cannot locate that error or establish enforcement. Check the individual policy’s mode or enabled flag and simulation results before drawing conclusions.

### Compare DLP distribution reports

If inventory shows `Pending` after the portal reports **Sync completed**, compare the distribution and sync fields independently. In 0.4.0 development, this example reads inventory once, requests Admin detail once per policy and shows only differences. It stops before any detail reads if inventory exceeds ten policies. For a larger inventory, add `-Identity` to the first command to select one policy locally.

```powershell
$inventory = @(Get-PurviewDlpCompliancePolicy -Status -ErrorAction Stop)
if ($inventory.Count -gt 10) { throw "Select fewer policies before requesting detail." }

$comparison = @(
    foreach ($policy in $inventory) {
        $detail = Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy.Guid -ErrorAction Stop
        [pscustomobject]@{
            PolicyGuid = $policy.Guid
            InventoryDistribution = $policy.DistributionStatus
            AdminDistribution = $detail.DistributionStatus
            InventorySync = $policy.DistributionSyncStatus
            AdminSync = $detail.DistributionSyncStatus
        }
    }
)
$comparison | Where-Object { $_.InventoryDistribution -ne $_.AdminDistribution -or $_.InventorySync -ne $_.AdminSync }
```

Run the comparison in one stable session. Discard it if the connection or policy configuration changes between requests. An empty result can mean the selected inventory was empty. A difference between [inventory and Admin detail](portal-coverage.md#dlp-policy-sync-status) does not establish a transition or prove enforcement at a particular location.

### Aggregate report validation

Auto-label `-Status`, DLP `-Status` and DLP `-WithDiagnostics` each read the inventory once. All three require HTTP 200 and validate every row before output, including rows outside the filter. An empty inventory can still return `ResultCode = 204` in the JSON body. `-Identity` matches the fields listed under DLP status, including `ExchangeObjectId`. Duplicate or unassigned GUIDs, missing names, malformed counters, service errors, partial responses (206 or `PartialContent`) and inconsistent counts stop the report. As with retention location lookups, envelopes and rows may omit `ResultStatus` or supply exactly `Success`. If present, `LastPage` must be Boolean true and `HasMore`, `HasMorePages` and `IsTruncated` must be Boolean false. Both `RecordCount` and `TotalResultCount` accept integer `-1` for unknown.

For all three reports, the envelope and individual rows may omit `ResultCode`. When present, the code must be integer `200` or one of the exact strings `"200"` and `"Success"`. Only an empty envelope may instead use integer `204` or the exact string `"204"`. A 204 response still requires consistent counts and paging, no service errors and either an empty array or explicit null `ResultData`. Null `value` is invalid. Null codes, signs, leading zeros, whitespace and other spellings stop the report.

All three reports reject control characters and Unicode line or paragraph separators in displayed text. DLP `-Status` rejects empty or whitespace-only status strings. DLP `-WithDiagnostics` and auto-label `-Status` preserve them. `LastSimulationCompletionDate` and `LastStatusUpdateTime` preserve null, empty strings, `DateTime` and `DateTimeOffset` values. Nonempty strings must be valid ISO calendar dates (`2024-02-29`) or timestamps (`2024-02-29T13:45:06.123Z` or `2024-02-29T13:45:06+05:30`). Auto-label status and DLP diagnostics preserve date strings during JSON decoding so offsets remain unchanged and invalid offsets such as `+15:00` fail validation. Other inventory views keep their existing date decoding. Invalid values stop the entire report without exposing the rejected value, even outside the identity filter.

DLP status always includes its nine fields. Auto-label status and DLP diagnostics omit missing status fields. Check `$row.PSObject.Properties.Name -contains 'MatchedItemsCount'` to distinguish a missing property from a reported null. Zero, false and `Unknown` retain their service values. These reports cannot establish enforcement, simulation completion or absence of matches.

### Manage DLP policies and rules

The lifecycle commands support `-WhatIf`, which previews the operation without making a request. `New` and `Set` support `-PassThru` to read back the affected record after an approved write. When no matching record is visible or a transient read fails, `-PassThru` makes up to three read attempts, 1.5 seconds apart. An ambiguous result stops readback immediately. If readback cannot confirm exactly one record, the cmdlet reports that the write completed and readback failed. Use `-AdditionalParameters` for advanced Admin API options. `-AdvancedRule` accepts JSON text or a PowerShell object or array to serialize.

```powershell
New-PurviewDlpCompliancePolicy -Name 'Devices Pilot' -EndpointDlpLocation All -Mode TestWithoutNotifications -WhatIf
Set-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -Mode TestWithNotifications -WhatIf
New-PurviewDlpComplianceRule -Name 'Devices Pilot Rule' -Policy 'Devices Pilot' -Comment 'Pilot rule' -WhatIf
Set-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -ReportSeverityLevel Low -WhatIf
Remove-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -WhatIf
Remove-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -WhatIf
```

### Preview a sender-scoped Exchange DLP policy

`ExchangeLocation All` alone covers all Exchange senders. Include [ExchangeSenderMemberOf](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/new-dlpcompliancepolicy#-exchangesendermemberof) in the same request to restrict the sender scope. Verify the distribution group, its members and its visibility in Purview first.

```powershell
New-PurviewDlpCompliancePolicy -Name 'Exchange pilot' -Mode Disable -ExchangeLocation All `
    -AdditionalParameters @{ ExchangeSenderMemberOf = @('pilot@example.test') } -WhatIf
```

A preview makes no request. After an approved disabled creation, verify the [stored sender restriction](portal-coverage.md#exchange-dlp-sender-scope) in Admin policy detail before considering activation.

To change only the mode of an existing policy, pass its GUID and `-Mode` to `Set-PurviewDlpCompliancePolicy`. Omit location and sender parameters. Check [Admin detail](#read-one-dlp-policy-by-guid) separately for distribution status. In the [Exchange lab comparison](portal-coverage.md#exchange-dlp-sender-scope), the policy reported `Enable` while distribution was still `Pending`.

## DLP Exact Data Match schema diagnostics

`Get-PurviewDlpEdmSchema` sends one directory GET with the portal's exact
`tenantId` query parameter. It defaults to the connected tenant. The getter
opts into the unstable route and streams any schema records. Use `-Raw` to
inspect the response envelope and its diagnostic fields.

```powershell
$edm = Get-PurviewDlpEdmSchema -Raw
[pscustomobject]@{
    ResultDataIsNull = $null -eq $edm.ResultData
    HasErrorData     = $null -ne $edm.ErrorData
    LastPage         = $edm.LastPage
}
```

The corrected stock candidate returned null `ResultData`, object
`ErrorData`, and `LastPage = $true`. A separate signed-in portal observation
showed HTTP 200 JSON with both counts at -1, `LastPage = $true`, and
`ErrorData` present. These observations qualify the request and diagnostic
envelope. Populated schema structure, business status semantics, and
continuation behavior remain unverified.

The returned envelope can contain tenant-specific service data, including in
`ErrorData` and extension fields. Share only redacted diagnostics and omit
raw payloads, tenant identifiers, and request headers from public logs and
issues.

## Endpoint DLP network share groups

Use `Get-PurviewEndpointDlpNetworkShareGroup -Name 'Finance'` or pass a group ID to `-Id`. Names match literally and case-insensitively. IDs match by GUID value, so braces and letter case do not affect the result. Both filters can be combined. Blank filters and invalid or all-zero IDs are rejected. Each row exposes `Name`, `Id`, `NetworkPaths` (an array even for one path) and `Raw` (the decoded group including extra fields). `Get-PurviewDlpSetting` returns the same rows in `NetworkShareGroups` and their count in `NetworkShareGroupCount`. Inventory alone does not establish whether a policy applies.

The observed PolicyConfig response had `ResultCode` equal to `Success`, `RecordCount` 1, `TotalResultCount` -1 and `LastPage` true. Each JSON string in the PSWS array decoded to the corresponding object in the grouped JSON. The populated record contained a string `groupName`, GUID text in `groupId` and one UNC path in the `networkPaths` string array. Object key order may differ. The reader checks that every group has a unique, nonzero GUID before filtering.

A verified empty inventory has one PolicyConfig record with `DlpNetworkShareGroupsPsws` equal to `[]` and `DlpNetworkShareGroups` containing the JSON string `{"groups":[]}`. In this case `Get-PurviewEndpointDlpNetworkShareGroup` emits no rows and `Get-PurviewDlpSetting` reports an empty `NetworkShareGroups` array and a `NetworkShareGroupCount` of zero.

The dedicated reader and non-raw `Get-PurviewDlpSetting` both stop on HTTP 206 before reporting any groups or count. If either field is missing, the representations disagree, or the response indicates failure or incomplete results, the dedicated reader throws. When the shared settings parser can read the record, both summary properties are `$null` for unverified inventories. Use `Get-PurviewDlpSetting -Raw` to inspect the original response.

A change to another endpoint setting can also replace the network share list. In 0.3.1, if parsing fails, drops a share entry or produces a group without a usable name, the setter stops before sending the replacement. Inspect the original settings with `Get-PurviewDlpSetting -Raw` and verify the groups in the portal before retrying.

## Endpoint DLP machine status history

`Get-PurviewEndpointDlpMachineStatusHistory` returns the Endpoint DLP service's
`TimeLabel` string and integer `TotalCount` for each bucket in response order.
An empty array yields no records. `Get-PurviewDeviceHealth` reports separate MTP
point counts for the standard device health windows.

Supply `-LastPolicyUpdateTime` explicitly for every request. A value such as
`2026-10-29T00:00:00Z` includes a time zone. The cmdlet stops before transport
if the cutoff is omitted. In Share My Labs, the seven-day request with an
explicit cutoff returned one typed bucket. The same lookback without a cutoff
returned HTTP 400. These observations qualify the cmdlet's supported request
shape. Service-wide requiredness, tenant availability, and minimum roles remain
unverified.

`-LookingBackInDays` remains optional. The cmdlet omits the query parameter
when it is unsupplied. Live behavior with the lookback omitted remains unverified.

## Live-verified portal getters

These proxy GET routes were verified with HTTP 200 JSON in a test tenant. Each
cmdlet accepts `-TenantId` and defaults to the connected tenant.

| Cmdlet | Purpose |
| --- | --- |
| `Get-PurviewAiDefaultWorkspace` | Read the default AI workspace. |
| `Get-PurviewAiOversharingAssessment` | List AI oversharing assessments. |
| `Get-PurviewComplianceManagerPremiumRegulationSummary` | Read the premium regulation summary. |
| `Get-PurviewComplianceManagerRegulationTemplate` | List Compliance Manager regulation templates. |
| `Get-PurviewComplianceManagerTenantFilter` | Read the Compliance Manager tenant filters. |
| `Get-PurviewComplianceManagerUserProfile` | Read the current Compliance Manager user profile. |
| `Get-PurviewDispositionStatistic` | List disposition statistics. |
| `Get-PurviewEndpointDlpLogCollectionSetting` | Read the Endpoint DLP log collection settings. |
| `Get-PurviewEndpointDlpMachineCount` | Read the Endpoint DLP machine count. |
| `Get-PurviewInformationProtectionTenantInfo` | Read Information Protection tenant information. |
| `Get-PurviewInsiderRiskIndicatorProfile` | List Insider Risk indicator profiles with counts. |
| `Get-PurviewInsiderRiskOnboardingChecklist` | Read the Insider Risk onboarding checklist. |
| `Get-PurviewSharePointAipSetting` | Read the SharePoint AIP integration and PDF sensitivity label settings. |

The AI workspace response includes `tenantId`, `id`, `name`, `aiPrimitivesUrl`,
and `securityCopilotUrl`.

Oversharing assessments, indicator profiles, regulation templates, and
disposition statistics stream records by default. Use `-Raw` to retain the
original JSON shape, including empty and singleton arrays. Filter regulation
templates locally with a name or title wildcard. Use `-Raw` on a separate call.

```powershell
Get-PurviewComplianceManagerRegulationTemplate -Name '*privacy*'
Get-PurviewComplianceManagerRegulationTemplate -Raw
```

SharePoint settings return one object with `TenantId`, `EnableAipIntegration`,
and `EnableSensitivityLabelForPdf`. A null endpoint payload is reported as
`$false`. Use `-Raw` to see the original payload for each setting.

## Nodoc spec candidate exports

`Get-PurviewNodocSpecCandidate -SpecPath <path>` reads local YAML. Without
`-SpecPath`, the cmdlet looks for local nodoc checkouts at its default paths
before falling back to the packaged JSON inventory. Both sources support
`-Surface` filtering.

| Inventory | Properties in export order | Provenance |
| --- | --- | --- |
| Local YAML | `SourceFile`, `Path`, `Surface`, `Family`, `OperationId`, `Summary`, `Confidence` | `SourceFile` is the full path to the YAML file. |
| Packaged JSON | `source`, `path`, `surface`, `family`, `operationId`, `confidence` | `source` is an inventory name such as `nodoc-purview-portal`. |

PowerShell property access is case-insensitive. Direct CSV and JSON exports
retain each inventory's property names, casing, and order. The packaged
inventory has no `Summary` field. Keeping the existing schemas preserves
header- and key-sensitive consumers. Scripts combining both sources need to
project explicit columns or keys and account for the two provenance fields.
YAML rows are deduplicated by path and sorted by surface, family, and path.
Packaged rows follow the JSON inventory order.

## Selecting mutation targets

- `Get-PurviewRoleGroup -Name` matches a group name or display name. To find groups containing a particular role, use `Get-PurviewRoleGroup | Where-Object { $_.RoleNames -contains 'Role name' }`.
- For a retention rule scoped to a policy, pipe the full record with its assigned rule identifier. If the service provides only a name, verify the intended rule before supplying an explicit identity.
- DLP rule and policy setters and removers prefer assigned identifiers in piped records. A failed response, duplicate target, or malformed identity stops processing of that envelope before the first change.
- For an Endpoint DLP application group, pipe the complete group to update its description. Supplying `-Application` explicitly replaces the membership. Preview the full replacement with `-WhatIf`.
- Piped restricted application and browser names are literal and case-sensitive. Explicit removal filters support wildcards.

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

By default, `Get-PurviewAuditSearchResult`, `Get-PurviewAuditSearchSummary`, and `Get-PurviewAuditEventAggregate` each read one history page. The history `ContinuationToken` is opaque. To read the next page for the same tenant, pass the token from the preceding result unchanged. Use the same `-PageSize` when supplied. Follow `HasMorePages` rather than inferring continuation from the service-reported page number or total counts. The summary uses the search history creation time and search user when available. To summarize a page already in memory, pipe it to `Get-PurviewAuditSearchSummary` or pass it with `-InputObject`. Both forms work locally. `Get-PurviewAuditEventAggregate -By User -ContinuationToken $auditPage.ContinuationToken` groups that next page's search jobs by search user. Aggregate counts and percentages describe the selected page.

Use `RecordCount` for the number of jobs on the returned page. In one lab read, the page contained four jobs even though the service reported zero for both `CurrentPageResultCount` and `TotalCount`. The summary preserves those values alongside `RecordCount`.

The history response can omit `hasMorePages`. When present, it must be a Boolean or a Boolean string such as `"true"` or `"false"`. Null, numeric values such as `1` and other malformed flags stop the read. A true flag requires a nonblank continuation token. By default, a nonempty job error message also stops the read. Use `Get-PurviewAuditSearchResult -RedactFailedJobErrors` to clear string `errorMessage` on copies of rows with status exactly `Failed` and two valid nonempty GUIDs in `jobId` and `requestId`. This affects both `Records` and `Raw`. Other fields, including search requests, remain visible. Service errors and nested error data still stop the read.

Each history page uses the Purview audit history endpoint with the requested page size. History and event reads stop before dispatch if the registered destination, HTTP method or active session changes during request preparation. If a request fails or the portal redirects, use `Connect-PurviewPortal` to reconnect and retry from the first page.

### Look up an existing audit search job

Use the `jobId` from a history row. Replace the example GUID with the ID of the job you want to check.

```powershell
$job = Get-PurviewAuditSearchJob -JobId '11111111-1111-4111-8111-111111111111' -MaxPages 10
```

The command reads visible history from the first page through the last, even after a match. It requests 150 jobs per page by default (`-PageSize 1` through `150`) and reads up to 10 pages by default (`-MaxPages 1` through `100`). A remaining continuation at the limit, a repeated token, an invalid job ID, a duplicate match or a rejected page stops the lookup without returning a partial result. A completed scan with no match means the job was absent from visible history. It does not establish expiration.

The result contains only `JobId`, `RequestId`, `Status`, `TotalItemCount`, `CreatedTimeUtc` and `CompletedTimeUtc`. Each ID must be a nonempty GUID. Their values may coincide. Only `JobId` selects a job. The portal uses `RequestId` when opening its records. This command makes no event requests. Read the service's item count alongside status. History page counts describe jobs.

`Status` accepts names of 1–64 ASCII characters starting with a letter and continuing with letters, digits or underscores. `TotalItemCount` accepts only nonnegative `Int32` or `Int64` values. Missing or unsupported values stay null, including hyphenated statuses, numeric strings and floating-point counts. The lookup enables `-RedactFailedJobErrors` on each history read.

A portal history read with `-PageSize 1` returned two distinct jobs across two pages. The lookup found the second job on the terminal page. Check `Status` before treating zero as a final count. In [one lab search](portal-coverage.md#audit-job-state-and-zero-results), history already showed zero items and a non-null completion field while the job was `Active`.

### Read events from a completed audit search

Use the `JobId` of an existing job returned by `Get-PurviewAuditSearchJob`, shown here as `$job`. The active connection must have both account and resource tenant verification set to `Verified`. Check the local verdicts with `Get-PurviewConnection -Status`. If needed, run `Get-PurviewConnection -VerifyIdentity` before the read.

```powershell
Get-PurviewAuditSearchEvent -JobId $job.JobId
```

The default reads a complete job of up to 150 events. For larger jobs, set `-MaxPages` from 1 through 20. For example, a job with 1,838 events needs 13 pages.

```powershell
Get-PurviewAuditSearchEvent -JobId $job.JobId -MaxPages 13
```

The command searches up to ten history pages for a unique job, independently of the event budget. The job must have status `Succeeded`, a completion time, an explicit Boolean `false` for `isRecordCountLimitExceeded` and an integer `totalItemCount` between zero and `150 × MaxPages`. Larger jobs fail before the first event request. A confirmed empty job emits nothing.

The portal returned twelve pages of 150 records and a final page of 38, all with distinct record IDs. Each request used `GET /apiproxy/adtsch/auditrecords/{requestId}?pageSize=150` with the job's validated request ID. The first request omits the continuation header. Each follow-up sent the preceding body's opaque `continuationToken` unchanged in `x-ms-continuationtoken`. Tokens may contain printable ASCII, including internal spaces. The reader preserves these spaces verbatim and rejects leading or trailing spaces, whitespace-only tokens, controls and non-ASCII characters. The terminal token was null. The reader also accepts an empty terminal string.

Each page must return HTTP 200 with no continuation header, null `auditSearchRequestMetadata` and integer zero for all six counters (`pageNumber`, `totalPages`, `pageSize`, `currentPageResultCount`, `resultIndexOffset` and `totalCount`). Nonterminal pages must contain 150 rows. The final page must account for the exact remainder. A repeated token, duplicate or empty record GUID, unsupported response or change to the verified connection stops the read before any output.

Only `JobId`, `RecordId`, `CreationDateUtc`, `Operation` and `RecordType` are returned. The service’s `creationDate` must match the observed UTC format `yyyy-MM-ddTHH:mm:ssZ` exactly, with literal `T` and `Z`, no surrounding whitespace and no fractional seconds.

Operation labels start with an ASCII letter and allow ASCII letters, digits, underscores, periods, spaces, hyphens and en dashes up to 128 characters. Trailing spaces are preserved. Record types must be JSON integers from 0 through 2,147,483,647.

### Graph v1.0 audit history transport

PurviewInternals intentionally uses portal-only authentication. Its audit-history cmdlets do not require Graph API permissions. The table describes the separate Graph API for reference.

| Aspect | Purview portal and module | Microsoft Graph v1.0 |
| --- | --- | --- |
| Job identity | The dashboard shows the search name. `Get-PurviewAuditSearchResult` exposes the portal job rows in `Records` as returned by `GetAuditLogSearch`. [Dashboard](https://learn.microsoft.com/en-us/purview/audit-search#search-job-dashboard) · [Cmdlet](../PurviewInternals/functions/Get-PurviewAuditSearchResult.ps1) | `GET /security/auditLog/queries` lists query objects with a unique `id` and a `displayName`. Audit events for a query come from the separate `/security/auditLog/queries/{auditLogQueryId}/records` collection. The list contract leaves portal-job visibility and shared IDs unspecified. [List queries](https://learn.microsoft.com/en-us/graph/api/security-auditcoreroot-list-auditlogqueries?view=graph-rest-1.0) · [Query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties) · [List records](https://learn.microsoft.com/en-us/graph/api/security-auditlogquery-list-records?view=graph-rest-1.0) |
| Subject and creator | The portal Users filter selects whose activity to search. The dashboard shows who created the job and when. The module summary prefers `SearchUser` and `CreatedTimeUtc` when present. [Search criteria](https://learn.microsoft.com/en-us/purview/audit-search#get-started-with-search) · [Dashboard](https://learn.microsoft.com/en-us/purview/audit-search#search-job-dashboard) · [Summary implementation](../PurviewInternals/internal/functions/DomainRecords.ps1#L16) | `userPrincipalNameFilters` selects whose activity to search. `filterStartDateTime` and `filterEndDateTime` bound the event window. The documented query schema omits job creator and creation time. [Query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties) |
| Keyword matching | Portal Keyword Search matches indexed audit common-schema content. The history cmdlet reads existing jobs. [Search criteria](https://learn.microsoft.com/en-us/purview/audit-search#get-started-with-search) | `keywordFilter` matches non-indexed, workload-specific properties in `auditData`, including `AppAccessContext`. Use dedicated filters such as `operationFilters` for indexed fields. [Query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties) |
| Truncation | Module counts describe the history page or carry service-reported history counters. The portal dashboard's per-job result count is approximate above 100,000, and Microsoft documents separate CSV export caps. [Cmdlet](../PurviewInternals/functions/Get-PurviewAuditSearchResult.ps1) · [Dashboard](https://learn.microsoft.com/en-us/purview/audit-search#search-job-dashboard) · [Job details](https://learn.microsoft.com/en-us/purview/audit-search#search-job-details-dashboard) | A query can report `succeeded` even if its records were capped. Check `isRecordCountLimitExceeded` directly. `approximateReturnedRecordCount` can fall on either side of `recordCountLimit`. Reaching the final page only exhausts the returned collection. [Query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties) · [Graph paging](https://learn.microsoft.com/en-us/graph/paging) |
| Continuation | The module sends the opaque `ContinuationToken` in `x-ms-continuationtoken` on the same portal history route and derives `HasMorePages` from the returned token. The committed lab receipt verified this at page size one. [Cmdlet](../PurviewInternals/functions/Get-PurviewAuditSearchResult.ps1) · [Lab receipt](../build/purview-browser-qualification.md#november-25-2026-lab-results) | For a Graph collection that returns `@odata.nextLink`, follow the full URL until it is absent. Query-list continuation advances through jobs, while record-list continuation advances through events for one job. [Graph paging](https://learn.microsoft.com/en-us/graph/paging) · [List queries](https://learn.microsoft.com/en-us/graph/api/security-auditcoreroot-list-auditlogqueries?view=graph-rest-1.0) · [List records](https://learn.microsoft.com/en-us/graph/api/security-auditlogquery-list-records?view=graph-rest-1.0) |

## Data Explorer classification counts

Available in the 0.4.0 [development checkout](../README.md#from-github).

```powershell
$aggregate = Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity
$aggregate.Records
$aggregate.SnapshotTimestamps
```

Pass one classification type in its native casing. The supported values are `Sensitivity`, `SensitiveInformationType`, `TrainableClassifier` and `Retention`. The command uses the active tenant and returns one object with `ClassificationType`, `Records` and `SnapshotTimestamps`. Each record has `ClassificationId` and the reported `Count`. Each snapshot has `CloudName` and the original UTC `Timestamp` string for the requested type.

The command preserves empty and singleton arrays. An empty records array means the service returned no rows for this request. A measured zero requires an explicit record with `Count` equal to zero. An empty snapshot array leaves the reporting time unknown. Invalid responses fail the whole read.

Use `-IncludeWorkloadCounts` for a breakdown within each classification.

```powershell
$aggregate = Get-PurviewDataExplorerAggregate -ClassificationType SensitiveInformationType -IncludeWorkloadCounts
foreach ($row in $aggregate.Records) {
    $row.WorkloadCounts | Select-Object @{Name='ClassificationId'; Expression={$row.ClassificationId}}, Workload, Count
}
```

Each record gains a `WorkloadCounts` array with one entry per reported workload. Missing workloads have no entry. The switch rejects an absent or malformed map, an unknown workload key or a sum that differs from the classification count. The default view ignores the map. Keep the snapshots with the result when comparing counts.

The command issues one aggregate request and reads only classification counts and associated snapshot metadata. The [portal comparison](portal-coverage.md#data-explorer-aggregates) covered selected counts for three types. Populated retention results and the portal's displayed reporting time still need verification.

## Data Explorer SharePoint locations

In the 0.4.0 development checkout, choose a `Sensitivity`, `SensitiveInformationType` or `TrainableClassifier` classification with a positive SharePoint count. Use an account with List Viewer access. The result includes site URLs, so treat it as sensitive.

```powershell
$labels = Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity -IncludeWorkloadCounts
$label = $labels.Records | Where-Object {
    $_.WorkloadCounts | Where-Object { $_.Workload -eq 'SharePoint' -and $_.Count -gt 0 }
} | Select-Object -First 1
if ($label) {
    $result = Get-PurviewDataExplorerLocation -ClassificationType Sensitivity -ClassificationId $label.ClassificationId -IncludeAggregateSnapshots
    $result.AggregateSnapshots | Format-Table CloudName, Timestamp
    $result.Locations | Format-Table Location, Count
}
```

The location command reads fresh workload totals, resolves the classification name through the registered `GetTypesV2` route and requests the SharePoint root once. It returns one object with `ClassificationType`, `ClassificationId`, `Workload`, `Count` and a `Locations` array. It never opens a site or file. Missing access or counts, ambiguous matches, file rows, continuation and inconsistent totals fail the read. Counts can change between requests. The [lab comparisons](portal-coverage.md#data-explorer-sharepoint-locations) did not establish a shared reporting time.

Use `-IncludeAggregateSnapshots` to keep the timestamps from the fresh aggregate used to check the SharePoint total. The `AggregateSnapshots` array contains the cloud name and UTC timestamp for each snapshot returned by that read. It can be empty. The switch adds no requests. These timestamps do not establish when the site counts were measured or when the underlying items were classified.

## Activity Explorer workload counts

**Planned for 0.4.0.** This switch is available in the [development checkout](../README.md#from-github). With 0.3.1, use [page mode](#activity-explorer-paging).

Use `Search-PurviewActivityExplorer -WorkloadSummary` to count activity records by workload without printing event details. The portal still sends the records to the module. The summary omits identities, users, paths, raw events and continuation tokens.

```powershell
$end = [datetime]::UtcNow
$summary = Search-PurviewActivityExplorer -WorkloadSummary -StartTime $end.AddDays(-7) -EndTime $end -PageSize 100 -MaxPages 5
$summary | Select-Object StartTime, EndTime, PagesRead, LimitReached, RecordCount,
    MissingWorkloadCount, DuplicateRecordCount, MissingIdentityCount
$summary.Workloads | Format-Table Workload, RecordCount
```

The default is one page. Set `-MaxPages` from 1 to 10. If `LimitReached` is true, more pages were available. Use [page mode](#activity-explorer-paging) separately to resume a search. Each page must return HTTP 200. Duplicate JSON fields, explicit truncation, a conflicting page record count or a failed page stop the summary without emitting partial counts.

Each returned row counts once, including repeated identities. Workload names group case-insensitively and retain their first spelling. A missing, null, empty or space-only workload increments `MissingWorkloadCount` instead of forming a group. Summary mode accepts workload labels made of ASCII letters, digits, spaces, hyphens and underscores. Other values stop the summary. Add `MissingWorkloadCount` to the workload totals to recover `RecordCount`. Identity counters follow the same rules as bounded page mode. These figures describe the returned activity records. They cannot establish unique item counts, classification totals or complete tenant coverage.

## Activity Explorer counts by activity

**Planned for 0.4.0.** Use `Search-PurviewActivityExplorer -ActivitySummary` in the [development checkout](../README.md#from-github) to see which activities occur most often in the returned records.

```powershell
$end = [datetime]::UtcNow
$summary = Search-PurviewActivityExplorer -ActivitySummary -StartTime $end.AddDays(-7) -EndTime $end -MaxPages 5
$summary | Select-Object PagesRead, LimitReached, RecordCount, MissingActivityCount,
    DuplicateRecordCount, MissingIdentityCount
$summary.Activities | Format-Table Activity, RecordCount
```

The command reads one page by default. Use `-MaxPages` from 1 to 10. A true `LimitReached` means more pages were available. The portal sends event records to the module, which returns only counts, activity labels, the UTC window and paging status. Choose one output mode per call (`-ActivitySummary`, `-WorkloadSummary` or `-AsPage`).

Each row counts once, including repeated identities. Groups use the service’s `Activity` label, ignore case and keep the first spelling. A missing, null, empty or space-only label increments `MissingActivityCount` even if the record has an `ActivityId`. Add this count to the group counts to recover `RecordCount`. Labels must contain only ASCII letters, digits, spaces, underscores or hyphens. An invalid label or failed page stops the entire report.

Two searches can return equal totals but different numbers of repeated identities. Check `DuplicateRecordCount` before comparing runs. To compare activities and workloads over exactly the same records, use one [bounded page report](#activity-explorer-paging) and group its `Records` locally. That mode includes individual event details.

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

For one buffered report, specify both `-AsPage` and `-MaxPages` (1–10). Even `-MaxPages 1` selects the report format.

```powershell
$report = Search-PurviewActivityExplorer -AsPage -PageSize 50 -MaxPages 2
$report | Select-Object PagesRead, HasMorePages, LimitReached, DuplicateRecordCount, MissingIdentityCount
if ($report.HasMorePages) {
    $next = $report.NextPageParameters
    # Resume with another bounded report.
    $batch = Search-PurviewActivityExplorer @next -MaxPages 2
    # To resume with one ordinary page instead, use this command.
    # $page = Search-PurviewActivityExplorer @next
}
```

`Records` retains every record in service order. `PagesRead` includes short and empty pages. `LimitReached` is true only when the limit stops the batch with continuation available. `NextPageParameters` resumes one page unless you supply a new limit. Page and identity counters restart with each batch, even when you resume from a previous report. When reconciling batches, also check for duplicate `RecordIdentity` values across batch boundaries.

A failed page, oversized response, repeated continuation cursor or connection change stops the batch without emitting a partial report. To protect identifiers and cursors, bounded page read failures use a generic error message and omit the inner exception.

`DuplicateRecordCount` counts each occurrence after the first of a nonblank `RecordIdentity` within this batch, using ordinal comparison without trimming. `MissingIdentityCount` counts absent, null, empty or whitespace-only identities. Object or array identities invalidate the batch. Ending continuation guarantees neither uniqueness nor source completeness.

The Activity Explorer response uses the Boolean `LastPage` to signal termination. A terminal response can still contain a nonempty `WaterMark`. The page object sets `HasMorePages` to false and clears `NextPageParameters` when `LastPage` is true.

Use only the cursor captured from a successful nonterminal response to the same query. If a resume throws, keep the last successful page and its continuation parameters. Microsoft documents the same `LastPage` check for the separate Security & Compliance PowerShell cmdlet `Export-ActivityExplorerData`. Its documented 120-second `PageCookie` lifetime applies to that cmdlet. The portal watermark lifetime remains unknown. [Microsoft Learn](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/export-activityexplorerdata?view=exchange-ps#-pagecookie)

The cmdlet sends compact JSON as `text/plain` through `Invoke-PurviewPageRequest` with the Activity Explorer page headers. `Get-PurviewPortalRequestHeader` refreshes the portal session when the XSRF cookie is missing or expired, then attaches the decoded token as `x-xsrf-token`. The request stops before dispatch if the cookie is still missing. The page request blocks redirects when it sends the XSRF header. A prior lab replay with the same content type and XSRF header returned HTTP 200 JSON for both the first page and the watermark resume. [Activity Explorer paging investigation](https://github.com/MSCloudInternals/PurviewInternals/issues/2)

## Tests

Use `-Focused` for a quick local check. The full suite includes those tests. CI runs the full suite once on each supported PowerShell version with Pester 6.2.0 when its inputs change.

```powershell
pwsh -NoProfile -File ./tests/pester.ps1 -Focused -Output Normal
pwsh -NoProfile -File ./tests/pester.ps1 -Output Normal
```

Both runs print the executable, PowerShell version, loaded Pester version, and test counts. The offline fixtures require loopback sockets.

The **Offline PowerShell tests** workflow selects checks from the complete PR merge diff. A newer revision cancels the previous run for that PR. Main requires up-to-date PRs and squash merges, so CI runs on the PR only. Dispatch the workflow manually to run all checks on a particular ref, including the Windows signature tests, browser tests and [MCP matrix](../mcp/README.md#local-setup).

### Choosing a regression test

Start with a bug, an observed response or a specific consequence of a broken contract. A synthetic case is useful when it demonstrates a risk such as reporting a partial inventory as empty or sending a write before validating a later row.

- Test alternate spellings and types at the shared parser. Keep a public command test for each distinct way the parser is called. [Policy reports](../tests/functions/PolicyReport.Tests.ps1) check both the response and a later row that the user's filter would hide.
- Exercise every write path with a valid first row followed by an invalid one. Assert zero writes. When several pipelines share a parser, run the remaining malformed formats through one representative pipeline. See [Exchange retention](../tests/functions/ExchangeRetentionCrud.Tests.ps1).
- Before removing a repeated case, temporarily break the behavior in a disposable copy and check that the remaining tests fail for the expected reason. Use `-Path` to run the affected files. The full run records per-test timings in `TestResults/TEST-PurviewInternals.xml`.

## Maintainer discovery workflow

Regenerate any saved adaptive scope plans that include create or remove requests. Admin command replay accepts only parameterless Get commands. An absolute admin request URL must use the configured portal origin. The mutation option applies only to separately defined flows.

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

Before submitting each Create form, the workflow appends and flushes the exact generated group name and section to the recovery receipt at `<OutputPath>.recovery.jsonl`. With the default output, look for `TestResults\Artifacts\purview-browser-captures.json.recovery.jsonl`, even if the capture JSON is missing. The receipt records an intended create, so check the named section to verify whether the exact group exists and belongs to this run. Before retrying, manually remove only that exact owned fixture if present and verify its absence. If identity or ownership is uncertain, stop and investigate. Recovery is manual and the row-action guards still apply to subsequent captures.

With `-BrowserUserDataDir`, `PURVIEW_CAPTURE_PROFILE_LOCK` means Playwright explicitly reported that Chromium failed to create the profile's ProcessSingleton. This diagnostic was verified with local Chromium on Linux. Close the browser using that user data directory, including its background processes, and retry. Chromium locks the user data directory, so choosing a different `-BrowserProfileDirectory` within it shares the lock. If the browser is already closed and the failure persists, use a separate dedicated capture user data directory. Leave lock files in place. Other launch failures retain their original Playwright errors. A generic browser-closed error alone does not establish a lock.

The profile-lock regression spec runs offline with Playwright. Set `PURVIEW_CAPTURE_PROFILE_LOCK_SMOKE=1` when running `purview-browser-profile-lock.spec.js` with the discovery config to also exercise a disposable profile with local Playwright Chromium.
