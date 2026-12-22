# Purview Admin API endpoints

## Purview Admin API endpoints for audit retention and compliance search

These commands use an active Purview portal connection. They send Admin API POST requests to `/apiproxy/admin/Beta/{TenantId}/InvokeCommand` with service type `Ucc` and client package version `1.1.722.14`. Use `-TenantId` to select a tenant explicitly.

| Cmdlet | Admin command | Local filters |
| --- | --- | --- |
| `Get-PurviewAuditLogRetentionPolicy` | `Get-UnifiedAuditLogRetentionPolicy` | `-Identity` |
| `Get-PurviewComplianceSearch` | `Get-ComplianceSearch` | `-Identity`, `-Case` |
| `Get-PurviewComplianceSearchAction` | `Get-ComplianceSearchAction` | `-Identity`, `-SearchName`, `-Action` |
| `Get-PurviewDlpSensitiveInformationTypeRulePackage` | `Get-DlpSensitiveInformationTypeRulePackage` | `-Identity`, `-Publisher` |
| `Get-PurviewComplianceCase` | `Get-ComplianceCase` | `-Identity`, `-Status` |

Filters match complete strings without regard to case. When you supply several filters, a record must match each one. Use `-Raw` by itself or with `-TenantId` to inspect the original Admin API payload, including any response envelope and array shape.

```powershell
Get-PurviewComplianceSearch -Case 'Investigation A'
Get-PurviewComplianceSearchAction -SearchName 'Investigation A mail'
Get-PurviewComplianceCase -Status 'Active'
```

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

Write commands support `-WhatIf` and `-Confirm`. To target an existing resource, supply an identity or pipe in the record from the corresponding getter. Case updates accept `-Description`, `-ExternalId`, or fields supplied through `-AdditionalParameters`. Search action creation requires `-SearchName` and `-Action` (`Preview`, `Export`, or `Purge`). Use `-PurgeType` with `-Action Purge`.

Create, update, close, start, and stop commands accept `-PassThru` and return a uniquely verified record after up to three readback attempts. For close, start, and stop, readback verifies the resource identity and reports the state returned at the time of the read.

```powershell
New-PurviewAuditLogRetentionPolicy -Name 'Audit pilot' -RetentionDuration OneYear -WhatIf
Get-PurviewComplianceSearch -Identity 'Investigation A mail' | Start-PurviewComplianceSearch -WhatIf
Get-PurviewComplianceCase -Identity 'Investigation A' | Close-PurviewComplianceCase -WhatIf
New-PurviewComplianceSearchAction -SearchName 'Investigation A mail' -Action Preview -WhatIf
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
