# Compliance Manager, governance, and Exchange endpoints

See the [Purview endpoint reference](purview-read-endpoints.md) for the other workloads.

## Compliance Manager

Each getter sends one POST to `https://purview.microsoft.com` with the JSON body `{"pageSize": n}`. Supply `-TenantId` to route to a specific tenant.

| Cmdlet | Path | Page size default and range | Local filters |
| --- | --- | --- | --- |
| `Get-PurviewComplianceManagerAssessment` | `/apiproxy/cpm/v1.0/Assessments/List` | 100, 1–500 | `Name`, `RegulationName`, `GroupName` |
| `Get-PurviewComplianceManagerImprovementAction` | `/apiproxy/cpm/v1.0/ImprovementActions/List` | 500, 1–1000 | `Title`, `ServiceName`, `ActionStatus` |

ShareMyLabs returned HTTP 200 and a JSON array from each endpoint during route verification. Assessment records included `name`, `groupName`, `groupId`, `productId`, `productName`, `regulationId`, `regulationName`, and `templateId`. Improvement action records included `id`, `title`, `serviceId`, `serviceName`, `score`, `maxScore`, `actionStatus`, and `AssignedTo`.

## Purview Ucc Admin API

These reads POST to `/apiproxy/admin/Beta/{tenantId}/InvokeCommand` with `x-servicetype: Ucc` and `x-clientpkgversion`. Their request body contains `CmdletInput.CmdletName`. Filters run locally.

| Cmdlet | Admin command | Referer path | Client page | Local filters |
| --- | --- | --- | --- | --- |
| `Get-PurviewCaseHoldRule` | `Get-CaseHoldRule` | `/ediscovery` | `eDiscovery` | `Identity`, `Name`, `Policy` |
| `Get-PurviewDeviceTenantPolicy` | `Get-DeviceTenantPolicy` | `/informationprotection` | `InformationProtection` | `Identity`, `Name` |
| `Get-PurviewDeviceConfigurationPolicy` | `Get-DeviceConfigurationPolicy` | `/informationprotection` | `InformationProtection` | `Identity`, `Name` |

The case hold rule getter recognizes `RuleId` as an identity and matches `Policy` against the policy name and identifier fields. Each route returned HTTP 200 during ShareMyLabs verification.

## Exchange Admin API

These commands use the same Admin API URL and include `x-clientpkgversion`. Exchange requests omit `x-servicetype`.

| Cmdlet | Admin command | Referer path | Client page | Local filters |
| --- | --- | --- | --- | --- |
| `Get-PurviewManagementRoleAssignment` | `Get-ManagementRoleAssignment` | `/permissions` | `Permissions` | `Identity`, `Name`, `Role`, `RoleAssignee` |
| `Get-PurviewRoleAssignmentPolicy` | `Get-RoleAssignmentPolicy` | `/permissions` | `Permissions` | `Identity`, `Name` |
| `Set-PurviewTransportJournalingConfig` | `Set-TransportConfig` | `/datagovernance/journaling` | `Journaling` | |

ShareMyLabs returned 218 management role assignments and one role assignment policy during route verification. The role assignee filter matches `RoleAssignee` or `RoleAssigneeName`.

The setter sends the supplied fields in `CmdletInput.Parameters`. Supply `-JournalingReportNdrTo`, `-VoicemailJournalingEnabled`, or a nonempty `-AdditionalParameters` hashtable. The setter supports `-WhatIf` and `-Confirm`. With `-PassThru`, it uses up to three `Get-TransportConfig` reads to confirm a unique configuration record. It verifies the supplied journaling settings, compares identity fields returned by both the write and the readback, and checks the active connection throughout the operation.

All getters combine supplied filters using exact, case-insensitive string comparisons. Use `-Raw` on its own to preserve the response shape, including an empty or single-item JSON array.
