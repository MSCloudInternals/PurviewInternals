# Purview Admin API endpoints

## Ucc Admin API endpoints

These commands use an active Purview portal connection. They send Admin API POST requests to `/apiproxy/admin/Beta/{TenantId}/InvokeCommand` with service type `Ucc` and client package version `1.1.722.14`. Use `-TenantId` to select a tenant explicitly.

| Cmdlet | Admin command | Local filters |
| --- | --- | --- |
| `Get-PurviewAuditLogRetentionPolicy` | `Get-UnifiedAuditLogRetentionPolicy` | `-Identity` |
| `Get-PurviewComplianceSearch` | `Get-ComplianceSearch` | `-Identity`, `-Case` |
| `Get-PurviewComplianceSearchAction` | `Get-ComplianceSearchAction` | `-Identity`, `-SearchName`, `-Action` |
| `Get-PurviewDlpSensitiveInformationTypeRulePackage` | `Get-DlpSensitiveInformationTypeRulePackage` | `-Identity`, `-Publisher` |
| `Get-PurviewComplianceCase` | `Get-ComplianceCase` | `-Identity`, `-Status` |
| `Get-PurviewDlpKeywordDictionary` | `Get-DlpKeywordDictionary` | `-Identity` |
| `Get-PurviewAppRetentionRule` | `Get-AppRetentionComplianceRule` | `-Identity`, `-Policy` |
| `Get-PurviewHoldCompliancePolicy` | `Get-HoldCompliancePolicy` | `-Identity` |
| `Get-PurviewSupervisoryReviewPolicy` | `Get-SupervisoryReviewPolicyV2` | `-Identity` |
| `Get-PurviewSupervisoryReviewRule` | `Get-SupervisoryReviewRule` | `-Identity`, `-Policy` |
| `Get-PurviewRetentionTagStorage` | `Get-ComplianceTagStorage` | `-Identity` |
| `Get-PurviewEDiscoveryCaseAdmin` | `Get-eDiscoveryCaseAdmin` | `-Identity` |

Filters match complete strings without regard to case. When you supply several filters, a record must match each one. Use `-Raw` by itself or with `-TenantId` to inspect the original Admin API payload, including any response envelope and array shape.

```powershell
Get-PurviewComplianceSearch -Case 'Investigation A'
Get-PurviewComplianceSearchAction -SearchName 'Investigation A mail'
Get-PurviewComplianceCase -Status 'Active'
```

### Searches for a Standard case

In 0.4.0 development, use `-ForCase` with a Standard case name when you need the service to select its searches.

```powershell
Get-PurviewComplianceSearch -ForCase 'Investigation A' |
    Select-Object Name, CaseId, Status
```

This sends one [`Get-ComplianceSearch -Case`](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-compliancesearch?view=exchange-ps#-case) request. An optional `-Identity` filter runs locally after collection validation. Omit `-Raw` and `-Case`. The existing `-Case` filter only examines the unscoped inventory and can miss searches.

In a disposable lab case, the unscoped inventory returned zero rows. The Admin case and identity requests each returned one `NotStarted` search whose `CaseId` matched the portal case ID. Only the identity request confirmed the selected mailbox. The list therefore cannot establish all search locations. No search was started or results retrieved.

### Check one search job

In 0.4.0 development, select a search from a Standard case, then use its job GUID for a single status read.

```powershell
$search = @(Get-PurviewComplianceSearch -ForCase 'Investigation A' -Identity 'Investigation A mail')
if ($search.Count -ne 1) { throw 'Expected one matching search.' }
Get-PurviewComplianceSearch -JobRunId $search[0].JobRunId
```

Use `-JobRunId` alone or with `-TenantId`. The command sends the GUID as [`Get-ComplianceSearch -Identity`](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-compliancesearch?view=exchange-ps#-identity). A missing target can cause the service to list searches. The command requires exactly one row with matching `JobRunId` and `Identity` and an assigned `CaseId`. It returns only `JobRunId`, `CaseId`, `Status` and `Items`. A missing count stays null. An incomplete response or service error stops the read.

Check `Status` before interpreting `Items`. In two disposable lab runs, the case list and a separate Admin detail read by search name agreed on `NotStarted`, `Starting` and `Completed`. Each pair had matching job IDs. The detail count was zero throughout. One search targeted the operator mailbox. The other used a generated address with mailbox validation disabled and also completed without a reported error. Neither run established how failed jobs appear. No result items were retrieved.

### Cases for a role group

Use `Get-PurviewEDiscoveryRoleMapping` to inspect role mappings. Other groups can contain the same role, as the [lab comparison](../build/purview-browser-qualification.md#role-mappings-and-case-assignments) shows.

In 0.4.0 development, use a known Purview role group name to check its Standard case assignments.

```powershell
Get-PurviewComplianceCase -ForRoleGroup 'Case Review' -Status Active |
    Select-Object Identity, Name, Status
```

The command sends the group name as [`Get-ComplianceCase -RoleGroup`](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-compliancecase?view=exchange-ps#-rolegroup) in one Admin request. It applies `-Identity` and `-Status` locally after validating the returned collection. A continuation or inconsistent count stops the read. Omit `-Raw` when specifying a group.

In a lab comparison, both case inventories showed two empty cases with matching IDs. The group filter returned zero cases before assignment. After we added a memberless custom Review group to one case in **Case settings → Permissions**, the filter returned only that case with the matching ID. Filtering for the other case returned no rows.

An empty result describes this operator's query. It cannot establish tenant-wide absence. A group assignment alone cannot identify individual members or establish effective access. Premium cases and restricted operators remain unverified.

### Related write commands

| Cmdlet | Admin command |
| --- | --- |
| `New-PurviewAuditLogRetentionPolicy` | `New-UnifiedAuditLogRetentionPolicy` |
| `Set-PurviewAuditLogRetentionPolicy` | `Set-UnifiedAuditLogRetentionPolicy` |
| `Remove-PurviewAuditLogRetentionPolicy` | `Remove-UnifiedAuditLogRetentionPolicy` |
| `New-PurviewComplianceSearch` | `New-ComplianceSearch` |
| `Set-PurviewComplianceSearch` | `Set-ComplianceSearch` |
| `Start-PurviewComplianceSearch` | `Start-ComplianceSearch` |
| `Stop-PurviewComplianceSearch` | `Stop-ComplianceSearch` |
| `Remove-PurviewComplianceSearch` | `Remove-ComplianceSearch` |
| `New-PurviewComplianceCase` | `New-ComplianceCase` |
| `Set-PurviewComplianceCase` | `Set-ComplianceCase` |
| `Close-PurviewComplianceCase` | `Close-ComplianceCase` |
| `Remove-PurviewComplianceCase` | `Remove-ComplianceCase` |
| `New-PurviewComplianceSearchAction` | `New-ComplianceSearchAction` |
| `Remove-PurviewComplianceSearchAction` | `Remove-ComplianceSearchAction` |
| `New-PurviewDlpKeywordDictionary` | `New-DlpKeywordDictionary` |
| `Set-PurviewDlpKeywordDictionary` | `Set-DlpKeywordDictionary` |
| `Remove-PurviewDlpKeywordDictionary` | `Remove-DlpKeywordDictionary` |
| `New-PurviewAppRetentionPolicy` | `New-AppRetentionCompliancePolicy` |
| `Set-PurviewAppRetentionPolicy` | `Set-AppRetentionCompliancePolicy` |
| `Remove-PurviewAppRetentionPolicy` | `Remove-AppRetentionCompliancePolicy` |
| `New-PurviewAppRetentionRule` | `New-AppRetentionComplianceRule` |
| `Set-PurviewAppRetentionRule` | `Set-AppRetentionComplianceRule` |
| `Remove-PurviewAppRetentionRule` | `Remove-AppRetentionComplianceRule` |
| `New-PurviewSupervisoryReviewPolicy` | `New-SupervisoryReviewPolicyV2` |
| `Set-PurviewSupervisoryReviewPolicy` | `Set-SupervisoryReviewPolicyV2` |
| `Remove-PurviewSupervisoryReviewPolicy` | `Remove-SupervisoryReviewPolicyV2` |
| `New-PurviewSupervisoryReviewRule` | `New-SupervisoryReviewRule` |
| `Set-PurviewSupervisoryReviewRule` | `Set-SupervisoryReviewRule` |
| `Remove-PurviewSupervisoryReviewRule` | `Remove-SupervisoryReviewRule` |
| `New-PurviewJournalRule` | `New-JournalRule` |
| `Set-PurviewJournalRule` | `Set-JournalRule` |
| `Enable-PurviewJournalRule` | `Enable-JournalRule` |
| `Disable-PurviewJournalRule` | `Disable-JournalRule` |
| `Remove-PurviewJournalRule` | `Remove-JournalRule` |
| `New-PurviewHoldCompliancePolicy` | `New-HoldCompliancePolicy` |
| `Set-PurviewHoldCompliancePolicy` | `Set-HoldCompliancePolicy` |
| `Remove-PurviewHoldCompliancePolicy` | `Remove-HoldCompliancePolicy` |
| `Add-PurviewEDiscoveryCaseAdmin` | `Add-eDiscoveryCaseAdmin` |
| `Remove-PurviewEDiscoveryCaseAdmin` | `Remove-eDiscoveryCaseAdmin` |
| `Update-PurviewEDiscoveryCaseAdmin` | `Update-eDiscoveryCaseAdmin` |

Write commands support `-WhatIf` and `-Confirm`. To target an existing resource, supply an identity or pipe in the record from the corresponding getter. Case updates accept `-Description`, `-ExternalId`, or fields supplied through `-AdditionalParameters`. Search action creation requires `-SearchName` and `-Action` (`Preview`, `Export`, or `Purge`). Use `-PurgeType` with `-Action Purge`.

Create, update, close, start, and stop commands accept `-PassThru` and return a uniquely verified record after up to three readback attempts. For close, start, and stop, readback verifies the resource identity and reports the state returned at the time of the read.

```powershell
New-PurviewAuditLogRetentionPolicy -Name 'Audit pilot' -RetentionDuration OneYear -WhatIf
Get-PurviewComplianceSearch -Identity 'Investigation A mail' | Start-PurviewComplianceSearch -WhatIf
Get-PurviewComplianceCase -Identity 'Investigation A' | Close-PurviewComplianceCase -WhatIf
New-PurviewComplianceSearchAction -SearchName 'Investigation A mail' -Action Preview -WhatIf
```

### Exchange journal rules

`Get-PurviewJournalRule` returns rule records in `.JournalRules` along with transport configuration. Pipe those records into the update, enable, disable, or remove cmdlet. Set, Enable, and Disable accept `-Name` to target a canonical name. Use `-Identity` to supply a name or assigned identifier such as a `RuleId`. Set requires at least one update.

New, Set, Enable, and Disable support `-PassThru` for up to three readback attempts. Readback verifies the rule identity and returns the configuration Exchange reports at the time of the read.

```powershell
New-PurviewJournalRule -Name 'Journal pilot' -JournalEmailAddress 'archive@example.com' -Scope Internal -Enabled $false -WhatIf
(Get-PurviewJournalRule -Name 'Journal pilot').JournalRules | Enable-PurviewJournalRule -WhatIf
```

### DLP keyword dictionaries

Create a dictionary by name and supply either raw bytes with `-FileData` or keywords with `-Terms`. The cmdlets trim keyword strings, discard blank entries, and encode the remaining terms as UTF-8 separated by line feeds. Updates require at least one change. Use `-PassThru` on create or update to read back a unique matching dictionary.

```powershell
New-PurviewDlpKeywordDictionary -Name 'Project keywords' -Terms 'Orchid', 'Café' -PassThru
Get-PurviewDlpKeywordDictionary -Identity 'Project keywords' | Set-PurviewDlpKeywordDictionary -Description 'Project terms' -WhatIf
Get-PurviewDlpKeywordDictionary -Identity 'Project keywords' | Remove-PurviewDlpKeywordDictionary -WhatIf
```

### Purview role groups

| Cmdlet | Admin command |
| --- | --- |
| `Get-PurviewRoleGroupMember` | `Get-RoleGroupMember` |
| `New-PurviewRoleGroup` | `New-RoleGroup` |
| `Set-PurviewRoleGroup` | `Set-RoleGroup` |
| `Remove-PurviewRoleGroup` | `Remove-RoleGroup` |
| `Add-PurviewRoleGroupMember` | `Add-RoleGroupMember` |
| `Remove-PurviewRoleGroupMember` | `Remove-RoleGroupMember` |
| `Update-PurviewRoleGroupMember` | `Update-RoleGroupMember` |

The commands use the Purview permissions client page. The member getter sends the required group `-Identity` to the service and accepts `-Raw` with it. To change an existing group, supply its name or ID, or pipe a role group record or an unambiguous response envelope. Write commands support `-WhatIf` and `-Confirm`.

Create a group with `-Name` and optionally supply `-Roles`, `-Members`, and `-Description`. Set requires a description or at least one field in `-AdditionalParameters`. On create and set, `-PassThru` uses up to three Admin API `Get-RoleGroup` reads to verify a unique record. On add or replace, `-PassThru` reads the current member list once after the write. To clear the entire membership, explicitly supply `-Members @()` to `Update-PurviewRoleGroupMember`.

```powershell
New-PurviewRoleGroup -Name 'Audit pilot' -Roles 'View-Only Audit Logs' -WhatIf
Get-PurviewRoleGroupMember -Identity 'Audit pilot'
Add-PurviewRoleGroupMember -Identity 'Audit pilot' -Member 'analyst@example.com' -WhatIf
Update-PurviewRoleGroupMember -Identity 'Audit pilot' -Members @() -WhatIf
```

### App retention, hold policies, and eDiscovery administrators

App retention rule creation requires the owning policy through `-Policy`. With `-PassThru`, creation verifies the rule name and policy ownership. App retention policy readback uses `Get-PurviewAppRetentionPolicy` and its existing Data Insights preview route.

Policy and rule updates require at least one change. Use `-Identity` or pipe records from the corresponding getter to update or remove them. `-AdditionalParameters` accepts extra Admin API parameters. Typed fields and request controls are reserved.

To [add or remove one administrator](endpoints.md#purview-ucc-admin-api), specify `-User`. `Update-PurviewEDiscoveryCaseAdmin` replaces the tenant's entire administrator list with the users supplied through `-Users`. Supply at least one user and include every administrator you want to retain. `-PassThru` returns the administrator records after verifying the replacement list in up to three reads.

```powershell
New-PurviewAppRetentionRule -Name 'App pilot' -Policy 'Pilot policy' -RetentionDuration 365 -WhatIf
Get-PurviewHoldCompliancePolicy -Identity 'Investigation A' | Set-PurviewHoldCompliancePolicy -ExchangeLocation investigator@example.com -WhatIf
Update-PurviewEDiscoveryCaseAdmin -Users admin1@example.com, admin2@example.com -WhatIf
```

### Supervisory review policies and rules

Policy writes accept `-Comment` and `-Reviewers`. Policy updates also accept `-AddReviewers` and `-RemoveReviewers`. Rule creation requires the owning `-Policy`. Rule writes accept `-Comment`, `-SamplingRate`, and `-Condition`.

Use `-Name` for a canonical name on updates, `-Identity` for a name or assigned ID, or pipe a record from the corresponding getter. Updates require at least one change. `-AdditionalParameters` accepts extra Admin API fields and reserves typed fields and request controls. With `-PassThru`, creates and updates use up to three getter reads to verify a unique record. Rule creation also verifies policy ownership.

```powershell
New-PurviewSupervisoryReviewPolicy -Name 'Review pilot' -Reviewers 'reviewer@example.com' -WhatIf
New-PurviewSupervisoryReviewRule -Name 'Pilot sample' -Policy 'Review pilot' -SamplingRate 10 -WhatIf
Get-PurviewSupervisoryReviewRule -Policy 'Review pilot' | Set-PurviewSupervisoryReviewRule -SamplingRate 20 -WhatIf
```

## Records Management file plan endpoints

File plan commands use the Purview Admin API with the Data Lifecycle Management labels client page and the Ucc service type.

| Property | Read | Create | Remove |
| --- | --- | --- | --- |
| Authority | `Get-PurviewFilePlanPropertyAuthority` | `New-PurviewFilePlanPropertyAuthority` | `Remove-PurviewFilePlanPropertyAuthority` |
| Category | `Get-PurviewFilePlanPropertyCategory` | `New-PurviewFilePlanPropertyCategory` | `Remove-PurviewFilePlanPropertyCategory` |
| Citation | `Get-PurviewFilePlanPropertyCitation` | `New-PurviewFilePlanPropertyCitation` | `Remove-PurviewFilePlanPropertyCitation` |
| Department | `Get-PurviewFilePlanPropertyDepartment` | `New-PurviewFilePlanPropertyDepartment` | `Remove-PurviewFilePlanPropertyDepartment` |
| Reference ID | `Get-PurviewFilePlanPropertyReferenceId` | `New-PurviewFilePlanPropertyReferenceId` | `Remove-PurviewFilePlanPropertyReferenceId` |
| Subcategory | `Get-PurviewFilePlanPropertySubCategory` | `New-PurviewFilePlanPropertySubCategory` | `Remove-PurviewFilePlanPropertySubCategory` |

Creation requires `-Name`. Subcategory creation also requires `-ParentCategory`, and citation creation accepts `-CitationJurisdiction`. Use `-PassThru` to return a uniquely verified record. Verification makes up to three read attempts after the write.

Removal accepts a name or ID through `-Identity`, or records from the corresponding getter through the pipeline. The pipeline resolves each whole record and prefers a stable identifier when available. You can also pipe response envelopes or dictionaries. Both creation and removal support `-WhatIf` and `-Confirm`.

```powershell
New-PurviewFilePlanPropertySubCategory -Name 'Invoices' -ParentCategory 'Finance' -PassThru
Get-PurviewFilePlanPropertyDepartment -Identity 'Finance' | Remove-PurviewFilePlanPropertyDepartment -WhatIf
```

## Portal proxy GET endpoints

These cmdlets use an active Purview portal connection. Each accepts `-TenantId` to override the connected tenant. The Insider Risk metrics and profile counts routes URL-encode the tenant in the path and send its original value in both tenant headers.

| Cmdlet | GET path | Default output |
| --- | --- | --- |
| `Get-PurviewRetentionEvent` | `/apiproxy/di/find/RetentionEvent` | Streams `ResultData` records |
| `Get-PurviewCustomTag` | `/apiproxy/di/find/CustomTag` | Streams `ResultData` records |
| `Get-PurviewInsiderRiskTag` | `/apiproxy/di/Find/InsiderRiskTag` | Streams `ResultData` records |
| `Get-PurviewProtectionCompliancePolicy` | `/apiproxy/di/find/ProtectionCompliancePolicy` | Streams `ResultData` records |
| `Get-PurviewBillingAccount` | `/apiproxy/cbill/PurviewAccount` | Returns the payload and streams array items |
| `Get-PurviewBillingConfiguration` | `/apiproxy/cbill/PurviewAccount/billing-config-details` | Returns the payload and streams array items |
| `Get-PurviewAIHubActionStatus` | `/apiproxy/cpm/v1.0/Tenant/AIHubActionsStatus` | Returns the payload and streams array items |
| `Get-PurviewTenantContext` | `/apiproxy/mtp/sccManagement/mgmt/TenantContext` | Returns the tenant context payload |
| `Get-PurviewRecommendedTask` | `/apiproxy/purviewplatform/api/v1/insight/RecommendedTasks` | Streams `value` or top-level array items |
| `Get-PurviewGetStartedTask` | `/apiproxy/purviewplatform/api/v1/insight/GetStartedTasks` | Streams `value` or top-level array items |
| `Get-PurviewInsiderRiskPolicyMetric` | `/apiproxy/insiderrisk/insiderrisk/api/v1.0/{tenantId}/PolicyMetrics` | Streams `value` or top-level array items |
| `Get-PurviewInsiderRiskIndicatorProfileCount` | `/apiproxy/insiderrisk/insiderrisk/api/v1.0/{tenantId}/IptIndicatorProfilesWithCounts` | Streams `value` or top-level array items |

Use `-Raw` with any cmdlet in the table except `Get-PurviewTenantContext` to return the original response payload, including its envelope and empty or singleton arrays. Collection getters skip null items in their default output.

## Exchange retention Admin API endpoints

These commands use the Exchange Admin API route for Messaging Records Management (MRM) policies and tags. They use the active Purview portal connection and accept `-TenantId` to select a tenant explicitly.

| Cmdlet | Admin command |
| --- | --- |
| `Get-PurviewExchangeRetentionPolicy` | `Get-RetentionPolicy` |
| `New-PurviewExchangeRetentionPolicy` | `New-RetentionPolicy` |
| `Set-PurviewExchangeRetentionPolicy` | `Set-RetentionPolicy` |
| `Remove-PurviewExchangeRetentionPolicy` | `Remove-RetentionPolicy` |
| `Get-PurviewExchangeRetentionTag` | `Get-RetentionPolicyTag` |
| `New-PurviewExchangeRetentionTag` | `New-RetentionPolicyTag` |
| `Set-PurviewExchangeRetentionTag` | `Set-RetentionPolicyTag` |
| `Remove-PurviewExchangeRetentionTag` | `Remove-RetentionPolicyTag` |

The getters accept a wildcard `-Name` filter against the name or identity. Use `-Raw` by itself or with `-TenantId` to inspect the validated response in its original shape. To update or remove an existing record, pass `-Identity` or pipe the record from its getter. Set commands also accept `-Name` to target the canonical name and require at least one update field. Create and update commands accept `-PassThru` for a uniquely verified record after up to three reads. All six write commands support `-WhatIf` and `-Confirm`.

```powershell
New-PurviewExchangeRetentionTag -Name 'Archive after one year' -Type Personal -RetentionEnabled $true -AgeLimitForRetention '365.00:00:00' -RetentionAction MoveToArchive -WhatIf
New-PurviewExchangeRetentionPolicy -Name 'Mailbox pilot' -RetentionPolicyTagLinks 'Archive after one year' -WhatIf
Get-PurviewExchangeRetentionPolicy -Name 'Mailbox pilot' | Set-PurviewExchangeRetentionPolicy -RetentionPolicyTagLinks 'Archive after one year' -WhatIf
```
