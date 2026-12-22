# Purview Admin API endpoints for audit retention and compliance search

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

## Related write commands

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

Write commands support `-WhatIf` and `-Confirm`. To target an existing policy or search, supply an identity or pipe in the record from the corresponding getter. Create, update, start, and stop commands accept `-PassThru` and return a uniquely verified record after up to three readback attempts. For start and stop, readback verifies the search identity and reports the state returned at the time of the read.

```powershell
New-PurviewAuditLogRetentionPolicy -Name 'Audit pilot' -RetentionDuration OneYear -WhatIf
Get-PurviewComplianceSearch -Identity 'Investigation A mail' | Start-PurviewComplianceSearch -WhatIf
```
