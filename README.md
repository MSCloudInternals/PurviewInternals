# PurviewInternals

<p align="center">
  <img src="docs/images/purviewinternals.webp" alt="PurviewInternals logo" width="560">
</p>

Welcome to PurviewInternals, the unofficial PowerShell module for the [Microsoft Purview portal](https://purview.microsoft.com/).

## Description

PurviewInternals lets you query Purview from PowerShell and automate selected configuration tasks. Use it to inspect audit search history, labels and retention policies, DLP settings, device inventory, eDiscovery cases, and the Data Catalog without clicking through each portal page.

## Disclaimer

This is a community project. It is not affiliated with, endorsed by, or supported by Microsoft. It uses undocumented portal APIs that may change without notice. Your account's roles, tenant licensing, and enabled workloads determine what you can access. Start with read-only commands in a test tenant, and use `-WhatIf` on supported write cmdlets before making changes.

## Key Features

- **Browser sign-in:** Connect interactively with a dedicated Chromium browser profile. Reuse that profile between runs, or start with a temporary profile using `-PrivateSession`.
- **Connection checks:** Verify the account and resource tenant through the active portal session, then view the last verification result without another request.
- **Read across workloads:** Inspect configuration and inventory for Audit, Information Protection, Data Lifecycle Management, DLP, eDiscovery, Insider Risk, and Data Catalog.
- **Scoped changes:** Preview supported changes to adaptive scopes, information barriers, and selected DLP settings and groups. Validation varies by operation; see the [roadmap](docs/roadmap.md) for current coverage.

## Installation

Requires PowerShell **7.6 or later** (`pwsh`). Offline CI exercises PowerShell 7.6 and 7.7. Windows PowerShell 5.1 is not supported.

To install a published version, use the [PowerShell Gallery](https://www.powershellgallery.com/packages/PurviewInternals).

```powershell
Install-PSResource -Name PurviewInternals -Repository PSGallery -Scope CurrentUser
Import-Module PurviewInternals
```

[0.3.1](CHANGELOG.md#031---policy-reporting-and-settings-reliability) improves DLP status checks and protects network share settings during updates. It keeps all 364 commands from 0.3.0.

The [development checkout](#from-github) adds Activity Explorer counts [by activity](docs/usage-reference.md#activity-explorer-counts-by-activity) and [by workload](docs/usage-reference.md#activity-explorer-workload-counts) for 0.4.0. Use `Get-Command Search-PurviewActivityExplorer -Syntax` to see which switches your installed version supports.

### From GitHub

The source checkout is unsigned. Only import from a clone you trust.

```powershell
git clone https://github.com/MSCloudInternals/PurviewInternals.git
Set-Location PurviewInternals
Import-Module ./PurviewInternals/PurviewInternals.psd1
```

## Usage

### Connect to Microsoft Purview

Browser sign-in requires a Chromium-based browser. On macOS, provide both `-BrowserPath` and `-ProfilePath` and use a dedicated profile directory.

```powershell
# Complete sign-in in the browser using the intended account and organization.
Connect-PurviewPortal

# Stop before querying or making changes unless both identity checks pass.
$identity = Get-PurviewConnection -VerifyIdentity
if (-not $identity.Connected -or
    $identity.AccountVerification -ne 'Verified' -or
    $identity.ResourceTenantVerification -ne 'Verified') {
    throw 'Verify the active Purview session before continuing.'
}

# Read the last verification result without making another request.
Get-PurviewConnection -Status
```

The browser can reuse sign-in state from the module's dedicated profile. If prompted, complete sign-in in the browser, including any passkey prompt the sign-in page offers. On Windows and Linux, use `-BrowserPath` to choose a supported Chromium browser or `-ProfilePath` to choose a different dedicated profile. Use `Connect-PurviewPortal -PrivateSession` when you don't want the active connection to retain a profile for reuse. See the [usage reference](docs/usage-reference.md#usage) for profile cleanup, alternate connection methods, and troubleshooting.

Use `Connect-PurviewPortalBySSO` or `Connect-PurviewPortal -SSO` for headless sign-in with a warm, dedicated SSO profile. Add `-Visible` to sign in interactively and warm that profile. Either mode can take `-TenantId` to require a match against the tenant verified through Microsoft Graph.

### Examples

```powershell
# Read label and retention configuration.
Get-PurviewSensitivityLabel
Get-PurviewRetentionPolicy

# Read a bounded set of device inventory pages.
Get-PurviewDevice -PageSize 50 -MaxPages 2
Get-PurviewDeviceHealth

# List eDiscovery cases.
Get-PurviewEDiscoveryCase

# Summarize a retrieved audit history page without another request.
$auditPage = Get-PurviewAuditSearchResult
$auditPage | Get-PurviewAuditSearchSummary
if ($auditPage.HasMorePages) {
    Get-PurviewAuditSearchResult -ContinuationToken $auditPage.ContinuationToken
}

# Preview an adaptive scope change without applying it.
New-PurviewAdaptiveScope -Name 'Pilot Users' -RawQuery "Department -eq 'Research'" -WhatIf

# Clear the module's active connection in this PowerShell session.
Disconnect-PurviewPortal
```

## Read-only MCP server

The local Purview MCP server exposes curated read-only tools for bounded reads. The operator configures authentication and selects the expected account and tenant. The server fails closed when it cannot verify the session. See the [MCP operator guide](mcp/README.md) for setup and the tool catalog.

## Available Cmdlets

| Cmdlet | Description |
| --- | --- |
| `Connect-PurviewPortal` | Connect to the Purview portal. |
| `Get-PurviewConnection` | Inspect the connection or verify the active account and resource tenant. |
| `Disconnect-PurviewPortal` | Clear the active module connection and cached tokens. |
| `Get-PurviewAuditLogRetentionPolicy`, `New-PurviewAuditLogRetentionPolicy`, `Set-PurviewAuditLogRetentionPolicy`, `Remove-PurviewAuditLogRetentionPolicy` | List and manage unified audit log retention policies. |
| `Set-PurviewAdminAuditLogConfig` | Update unified audit ingestion and administrator audit logging. |
| `Get-PurviewComplianceSearch`, `New-PurviewComplianceSearch`, `Set-PurviewComplianceSearch`, `Start-PurviewComplianceSearch`, `Stop-PurviewComplianceSearch`, `Remove-PurviewComplianceSearch` | List and manage compliance searches. |
| `Get-PurviewComplianceSearchAction`, `New-PurviewComplianceSearchAction`, `Remove-PurviewComplianceSearchAction` | List, create, and remove preview, export, and purge actions for compliance searches. |
| `Get-PurviewDlpSensitiveInformationTypeRulePackage` | List sensitive information type rule packages. |
| `New-PurviewDlpSensitiveInformationTypeRulePackage` | Import a sensitive information type rule package from file bytes. |
| `Set-PurviewDlpSensitiveInformationTypeRulePackage` | Update a sensitive information type rule package from file bytes. |
| `Remove-PurviewDlpSensitiveInformationTypeRulePackage` | Remove a sensitive information type rule package. |
| `New-PurviewRoleGroup`, `Set-PurviewRoleGroup`, `Remove-PurviewRoleGroup` | Create, update, and remove Purview role groups. [Admin API endpoint reference](docs/purview-read-endpoints.md#purview-role-groups). |
| `Get-PurviewRoleGroupMember`, `Add-PurviewRoleGroupMember`, `Remove-PurviewRoleGroupMember`, `Update-PurviewRoleGroupMember` | List, add, remove, and replace role group members. [Admin API endpoint reference](docs/purview-read-endpoints.md#purview-role-groups). |
| `Get-PurviewComplianceCase`, `New-PurviewComplianceCase`, `Set-PurviewComplianceCase`, `Close-PurviewComplianceCase`, `Remove-PurviewComplianceCase` | List, create, update, close, and remove compliance cases. [Admin API endpoint reference](docs/purview-read-endpoints.md). |
| `Get-PurviewDlpKeywordDictionary`, `New-PurviewDlpKeywordDictionary`, `Set-PurviewDlpKeywordDictionary`, `Remove-PurviewDlpKeywordDictionary` | Manage DLP keyword dictionaries using raw bytes or keyword strings. [Admin API endpoint reference](docs/purview-read-endpoints.md). |
| `Get-PurviewExchangeRetentionPolicy`, `New-PurviewExchangeRetentionPolicy`, `Set-PurviewExchangeRetentionPolicy`, `Remove-PurviewExchangeRetentionPolicy` | List and manage Exchange mailbox retention policies. |
| `Get-PurviewExchangeRetentionTag`, `New-PurviewExchangeRetentionTag`, `Set-PurviewExchangeRetentionTag`, `Remove-PurviewExchangeRetentionTag` | List and manage Exchange mailbox retention tags. |
| `Get-PurviewAppRetentionPolicy`, `New-PurviewAppRetentionPolicy`, `Set-PurviewAppRetentionPolicy`, `Remove-PurviewAppRetentionPolicy` | List and manage app retention policies. |
| `Get-PurviewAppRetentionRule`, `New-PurviewAppRetentionRule`, `Set-PurviewAppRetentionRule`, `Remove-PurviewAppRetentionRule` | List and manage rules for app retention policies. |
| `New-PurviewRetentionEvent`, `Remove-PurviewRetentionEvent` | Create and remove records management retention events. |
| `Get-PurviewHoldCompliancePolicy`, `New-PurviewHoldCompliancePolicy`, `Set-PurviewHoldCompliancePolicy`, `Remove-PurviewHoldCompliancePolicy` | List and manage hold compliance policies. |
| `Get-PurviewSupervisoryReviewPolicy`, `New-PurviewSupervisoryReviewPolicy`, `Set-PurviewSupervisoryReviewPolicy`, `Remove-PurviewSupervisoryReviewPolicy` | List and manage supervisory review policies. |
| `Get-PurviewSupervisoryReviewRule`, `New-PurviewSupervisoryReviewRule`, `Set-PurviewSupervisoryReviewRule`, `Remove-PurviewSupervisoryReviewRule` | List and manage supervisory review rules. |
| `Get-PurviewJournalRule`, `New-PurviewJournalRule`, `Set-PurviewJournalRule`, `Enable-PurviewJournalRule`, `Disable-PurviewJournalRule`, `Remove-PurviewJournalRule` | List, create, update, enable, disable, and remove Exchange journal rules. |
| `Get-PurviewTransportJournalingConfig`, `Set-PurviewTransportJournalingConfig` | Read or update the journal-report NDR destination and voicemail journaling setting. [Endpoint reference](docs/endpoints.md#exchange-admin-api) |
| `Get-PurviewRetentionTagStorage` | List retention tag storage records. |
| `Get-PurviewEDiscoveryCaseAdmin`, `Add-PurviewEDiscoveryCaseAdmin`, `Remove-PurviewEDiscoveryCaseAdmin`, `Update-PurviewEDiscoveryCaseAdmin` | List administrators, add or remove one user, or replace the entire list. |
| `Get-PurviewManagementRole`, `New-PurviewManagementRole`, `Remove-PurviewManagementRole` | List Exchange roles, create a custom role from a parent, or remove a role. |
| `Get-PurviewAuditSearchResult` | Read one page of audit search history. |
| `Get-PurviewAuditSearchJob` | [Look up a job by ID](docs/usage-reference.md#look-up-an-existing-audit-search-job) across visible history (10 pages by default, up to 100). |
| `Get-PurviewAuditSearchEvent` | [Read event metadata](docs/usage-reference.md#read-events-from-a-completed-audit-search) from a completed job. The entire job must fit within one page by default. Use `-MaxPages` for up to 20 pages. |
| `Search-PurviewActivityExplorer` | Read one page of records or use `-AsPage -MaxPages` with a limit of 1–10 for a [resumable report](docs/usage-reference.md#activity-explorer-paging). |
| `Get-PurviewAuditSearchSummary` | Summarize audit search jobs, including from a page already in memory. |
| `Get-PurviewCopilotDataShareSetting` | Read the Security Copilot data-sharing settings payload from the Purview portal. |
| `Get-PurviewDevice` | Query endpoint device inventory with bounded paging. |
| `Get-PurviewDeviceHealth` | Retrieve endpoint device health counts. |
| `Get-PurviewEndpointDlpNetworkShareGroup` | List [network share groups and paths](docs/usage-reference.md#endpoint-dlp-network-share-groups) or filter by name or ID. |
| `Get-PurviewEndpointDlpMachineStatusHistory` | Retrieve aggregate Endpoint DLP machine counts over time. |
| `Set-PurviewAdaptiveScope` | Update an adaptive scope query or description. |
| `Set-PurviewInformationBarrierSegment` | Update an information barrier segment's user group filter. |
| `Set-PurviewInformationBarrierPolicy` | Update an information barrier policy's state, segment rules, or moderation setting. |
| `New-PurviewAlertPolicy`, `Set-PurviewAlertPolicy`, `Remove-PurviewAlertPolicy` | Create, update, or remove an alert policy. [Usage examples](docs/usage-reference.md#adaptive-scopes-information-barriers-and-alert-policies). |
| `New-PurviewSensitivityLabel`, `Set-PurviewSensitivityLabel`, `Remove-PurviewSensitivityLabel` | Manage sensitivity labels. |
| `New-PurviewSensitivityLabelPolicy`, `Set-PurviewSensitivityLabelPolicy`, `Remove-PurviewSensitivityLabelPolicy` | Manage sensitivity label publishing policies. |
| `New-PurviewRetentionLabel`, `Set-PurviewRetentionLabel`, `Remove-PurviewRetentionLabel` | Manage retention labels. |
| `New-PurviewRetentionPolicy`, `Set-PurviewRetentionPolicy`, `Remove-PurviewRetentionPolicy` | Manage retention policies and their locations. |
| `Get-PurviewRetentionRule`, `New-PurviewRetentionRule`, `Set-PurviewRetentionRule`, `Remove-PurviewRetentionRule` | List and manage rules within retention policies. [Usage examples](docs/usage-reference.md#sensitivity-labels-and-retention). |
| `Get-PurviewAutoSensitivityLabelPolicy` | List auto-label policies or use `-Status` for [aggregate policy status](docs/usage-reference.md#auto-sensitivity-labeling). |
| `New-PurviewAutoSensitivityLabelPolicy`, `Set-PurviewAutoSensitivityLabelPolicy`, `Remove-PurviewAutoSensitivityLabelPolicy` | Manage auto-sensitivity label policies and their locations. [Usage examples](docs/usage-reference.md#auto-sensitivity-labeling). |
| `Get-PurviewAutoSensitivityLabelRule`, `New-PurviewAutoSensitivityLabelRule`, `Set-PurviewAutoSensitivityLabelRule`, `Remove-PurviewAutoSensitivityLabelRule` | List and manage rules within auto-sensitivity label policies. [Usage examples](docs/usage-reference.md#auto-sensitivity-labeling). |
| `Get-PurviewFilePlanPropertyAuthority`, `Get-PurviewFilePlanPropertyCategory`, `Get-PurviewFilePlanPropertyCitation`, `Get-PurviewFilePlanPropertyDepartment`, `Get-PurviewFilePlanPropertyReferenceId`, `Get-PurviewFilePlanPropertySubCategory` | List Records Management file plan properties. [Usage examples](docs/usage-reference.md#records-management-file-plan-properties). |
| `New-PurviewFilePlanPropertyAuthority`, `Remove-PurviewFilePlanPropertyAuthority` | Create or remove a file plan authority. [File plan command reference](docs/purview-read-endpoints.md#records-management-file-plan-endpoints). |
| `New-PurviewFilePlanPropertyCategory`, `Remove-PurviewFilePlanPropertyCategory` | Create or remove a file plan category. |
| `New-PurviewFilePlanPropertyCitation`, `Remove-PurviewFilePlanPropertyCitation` | Create or remove a file plan citation. |
| `New-PurviewFilePlanPropertyDepartment`, `Remove-PurviewFilePlanPropertyDepartment` | Create or remove a file plan department. |
| `New-PurviewFilePlanPropertyReferenceId`, `Remove-PurviewFilePlanPropertyReferenceId` | Create or remove a file plan reference ID. |
| `New-PurviewFilePlanPropertySubCategory`, `Remove-PurviewFilePlanPropertySubCategory` | Create or remove a file plan subcategory. |
| `Get-PurviewDlpCompliancePolicy` | List, summarize, or filter DLP compliance policies and use `-Status` to [check distribution, sync and simulation status](docs/usage-reference.md#check-dlp-policy-status). Use `-WithDiagnostics` for [inventory diagnostics](docs/usage-reference.md#check-dlp-policy-diagnostics) or `-AdminDetail` for [one policy GUID](docs/usage-reference.md#read-one-dlp-policy-by-guid). |
| `Get-PurviewDlpPolicyMap` | [Trace rules to policies](docs/usage-reference.md#map-dlp-rules-to-policies) and check distribution status across policies (0.4.0 development) |
| `Get-PurviewDlpComplianceRule` | List DLP compliance rules, filter inventory locally or [verify rules for one policy GUID](docs/usage-reference.md#verify-rules-for-one-dlp-policy). |
| `New-PurviewDlpCompliancePolicy`, `Set-PurviewDlpCompliancePolicy`, `Remove-PurviewDlpCompliancePolicy` | Manage DLP compliance policies, including Endpoint DLP device scope. [Usage examples](docs/usage-reference.md#dlp-compliance-policies-and-rules). |
| `New-PurviewDlpComplianceRule`, `Set-PurviewDlpComplianceRule`, `Remove-PurviewDlpComplianceRule` | Manage DLP compliance rules. [Usage examples](docs/usage-reference.md#dlp-compliance-policies-and-rules). |
| `Get-PurviewDlpEdmSchema` | Inspect the directory response for DLP Exact Data Match schemas. [Usage example](docs/usage-reference.md#dlp-exact-data-match-schema-diagnostics). |
| `Get-PurviewDataExplorerLocation` | Read [SharePoint site counts](docs/usage-reference.md#data-explorer-sharepoint-locations) for a sensitivity label, sensitive information type or trainable classifier. |
| `Get-PurviewDataExplorerAggregate` | Read [classification counts and snapshots](docs/usage-reference.md#data-explorer-classification-counts) for one Data Explorer type in the active tenant (0.4.0 development). |
| `Get-PurviewMipSavedQuery` | Inspect one saved-query response using the native Content Explorer tenant filter and page size of 100 by default. |
| `Get-PurviewSensitivityLabel` | List sensitivity labels. |
| `Get-PurviewRetentionPolicy` | List retention policies or [check configured bindings by location](docs/usage-reference.md#sensitivity-labels-and-retention) with `-Location` and `-Workload`. |
| `Get-PurviewEDiscoveryCase` | List or filter eDiscovery cases. |
| `Get-PurviewInsiderRiskPolicy` | List Insider Risk Management policies. |
| `Search-PurviewCatalog` | Search a provisioned Purview Data Catalog. |
| `Get-PurviewClassificationType` | Read Data Governance classification definitions for the four Home page types. Use `-Types` to supply an array of individual names. |

### Compliance Manager, governance, and Exchange administration

| Cmdlet | Purpose |
| --- | --- |
| `Get-PurviewComplianceManagerAssessment` | List one page of Compliance Manager assessments with optional name, regulation, and group filters. |
| `Get-PurviewComplianceManagerImprovementAction` | Filter improvement actions by title, service and status. Use [`-WorkListSize`](docs/endpoints.md#improvement-action-work-list) for a bounded list and omitted count. |
| `Get-PurviewCaseHoldRule`, `New-PurviewCaseHoldRule`, `Set-PurviewCaseHoldRule`, `Remove-PurviewCaseHoldRule` | List and manage eDiscovery case hold rules. |
| `Get-PurviewDeviceTenantPolicy`, `New-PurviewDeviceTenantPolicy`, `Set-PurviewDeviceTenantPolicy`, `Remove-PurviewDeviceTenantPolicy` | List and manage device tenant policies. |
| `Get-PurviewDeviceConfigurationPolicy`, `New-PurviewDeviceConfigurationPolicy`, `Set-PurviewDeviceConfigurationPolicy`, `Remove-PurviewDeviceConfigurationPolicy` | List and manage device configuration policies. |
| `Get-PurviewManagementRoleAssignment`, `New-PurviewManagementRoleAssignment`, `Set-PurviewManagementRoleAssignment`, `Remove-PurviewManagementRoleAssignment` | List and manage Exchange management role assignments. |
| `Get-PurviewRoleAssignmentPolicy` | List Exchange role assignment policies or filter by identity or name. |
| `New-PurviewRoleAssignmentPolicy` | Create an Exchange role assignment policy. |
| `Set-PurviewRoleAssignmentPolicy` | Update an Exchange role assignment policy. |
| `Remove-PurviewRoleAssignmentPolicy` | Remove an Exchange role assignment policy. |
| `Get-PurviewTransportRule`, `New-PurviewTransportRule`, `Set-PurviewTransportRule`, `Enable-PurviewTransportRule`, `Disable-PurviewTransportRule`, `Remove-PurviewTransportRule` | List, create, update, enable, disable, and remove Exchange transport rules. [Endpoint reference](docs/endpoints.md#exchange-admin-api) |
| `Get-PurviewOrganizationConfig`, `Set-PurviewOrganizationConfig` | Read or update Exchange organization settings, including MailTips and audit settings. |
| `Get-PurviewAcceptedDomain`, `New-PurviewAcceptedDomain`, `Set-PurviewAcceptedDomain`, `Remove-PurviewAcceptedDomain` | Manage accepted domains, domain types, and the default domain. |
| `Get-PurviewRemoteDomain`, `New-PurviewRemoteDomain`, `Set-PurviewRemoteDomain`, `Remove-PurviewRemoteDomain` | Manage remote domains and their reply, forwarding, and reporting settings. |
| `Get-PurviewInboundConnector`, `New-PurviewInboundConnector`, `Set-PurviewInboundConnector`, `Remove-PurviewInboundConnector` | Manage inbound mail-flow connectors, sender restrictions, and TLS requirements. |
| `Get-PurviewOutboundConnector`, `New-PurviewOutboundConnector`, `Set-PurviewOutboundConnector`, `Remove-PurviewOutboundConnector` | Manage outbound mail-flow connectors, recipient domains, smart hosts, and TLS settings. |

Preview a change by piping a connector, accepted domain, or remote domain to its setter with `-WhatIf`. Use `-PassThru` on a create or update to verify the resulting record.

```powershell
Get-PurviewInboundConnector -Name 'Partner mail' | Set-PurviewInboundConnector -RequireTls $true -WhatIf
Get-PurviewAcceptedDomain -DomainName 'example.org' | Set-PurviewAcceptedDomain -DomainType InternalRelay -WhatIf
Get-PurviewRemoteDomain -DomainName 'example.org' | Set-PurviewRemoteDomain -AutoForwardEnabled $false -WhatIf
```

See the [endpoint reference](docs/endpoints.md) for request contracts and filter behavior.

### Live-verified portal getters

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

See the [usage reference](docs/usage-reference.md#live-verified-portal-getters) for response shapes and filtering.

### Additional portal proxy getters

| Cmdlet | Purpose |
| --- | --- |
| `Get-PurviewRetentionEvent` | List retention events. |
| `Get-PurviewCustomTag` | List custom tags. |
| `Get-PurviewInsiderRiskTag` | List Insider Risk tags. |
| `Get-PurviewProtectionCompliancePolicy` | List protection compliance policies. |
| `Get-PurviewBillingAccount` | Read the Purview billing account. |
| `Get-PurviewBillingConfiguration` | Read Purview billing configuration details. |
| `Get-PurviewAIHubActionStatus` | Read AI Hub action status. |
| `Get-PurviewTenantContext` | Read the Purview tenant context. |
| `Get-PurviewRecommendedTask` | List recommended tasks. |
| `Get-PurviewGetStartedTask` | List get-started tasks. |
| `Get-PurviewInsiderRiskPolicyMetric` | List Insider Risk policy metrics. |
| `Get-PurviewInsiderRiskIndicatorProfileCount` | List Insider Risk indicator profiles with counts. |
| `Get-PurviewInsiderRiskActivityAggregate` | Summarize activity involving sensitivity labels. |
| `Get-PurviewInsiderRiskAgentRiskAggregate` | Read agent counts by risk level. |
| `Get-PurviewMcasAppConnector` | Inspect Cloud Apps connectors, the reported total and whether more results exist. |
| `Get-PurviewSubscribedSku` | Compare consumed and prepaid license units by SKU. |
| `Get-PurviewDirectoryRole` | List directory roles and their role template IDs. |
| `Get-PurviewServiceAnnouncementMessage` | Filter service announcements by category, service or major change. |
| `Get-PurviewConditionalAccessPolicy` | List Conditional Access policies by name or state. |

Service announcements default to one page of 50 messages. For example, `Get-PurviewServiceAnnouncementMessage -Service 'Exchange*' -MajorChangeOnly -MaxPages 3` checks up to three pages for major Exchange changes.

See [Insider Risk, Cloud Apps and Graph endpoints](docs/endpoints.md#insider-risk-cloud-apps-and-graph) and the [proxy GET endpoint reference](docs/purview-read-endpoints.md#portal-proxy-get-endpoints) for paths and output shapes.

### eDiscovery read cmdlets

- `Get-PurviewEDiscoveryCase`
- `Get-PurviewEDiscoveryCaseAdmin`
- `Get-PurviewEDiscoveryRoleMapping`

### Preview Admin API changes

Use `Add-PurviewEDiscoveryCaseAdmin` or `Remove-PurviewEDiscoveryCaseAdmin` to change one administrator. Reserve `Update-PurviewEDiscoveryCaseAdmin` for replacing the full list. Preview individual changes with `-WhatIf`.

```powershell
Add-PurviewEDiscoveryCaseAdmin -User admin@example.com -WhatIf
Get-PurviewManagementRoleAssignment -Name 'Pilot' | Set-PurviewManagementRoleAssignment -Enabled $false -WhatIf
New-PurviewManagementRole -Name 'Pilot Reader' -Parent 'View-Only Recipients' -WhatIf
```

List every exported command or open its help from PowerShell:

```powershell
Get-Command -Module PurviewInternals
Get-Help Connect-PurviewPortal -Full
```

## Contributing

See the [roadmap](docs/roadmap.md), [portal coverage by solution](docs/portal-coverage.md), and [open verification work](TODO.md). The [usage reference](docs/usage-reference.md) includes advanced examples, route qualification notes, and the [offline test commands](docs/usage-reference.md#tests). Keep tenant data, credentials, and raw diagnostic captures out of issues and pull requests.

Related modules: [XDRInternals](https://github.com/MSCloudInternals/XDRInternals) and [M365Internals](https://github.com/MSCloudInternals/M365Internals).

## License

[MIT](LICENSE).
