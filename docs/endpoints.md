# Purview portal, governance, and Exchange endpoints

See the [Purview endpoint reference](purview-read-endpoints.md) for the other workloads.

## Insider Risk, Cloud Apps and Graph

These read-only commands send GET requests through `https://purview.microsoft.com/apiproxy`. Each accepts `-TenantId`. The service returned HTTP 200 with JSON for all seven endpoints during route verification.

| Cmdlet | Path after `/apiproxy` | Page profile | Local filters |
| --- | --- | --- | --- |
| `Get-PurviewInsiderRiskActivityAggregate` | `/insiderrisk/insiderrisk/api/v1.0/{tenantId}/overview/activitySensitiveLabeledAggregate` | InsiderRisk | |
| `Get-PurviewInsiderRiskAgentRiskAggregate` | `/insiderrisk/insiderrisk/api/v1.0/{tenantId}/overview/agentRiskLevelAggregate` | InsiderRisk | |
| `Get-PurviewMcasAppConnector` | `/mcas/cas/api/v1/app_connectors/` | InsiderRisk | |
| `Get-PurviewSubscribedSku` | `/msgraph/v1.0/subscribedSkus` | Home | `SkuPartNumber` |
| `Get-PurviewDirectoryRole` | `/msgraph/v1.0/directoryRoles` | Permissions | `DisplayName` |
| `Get-PurviewServiceAnnouncementMessage` | `/msgraph/v1.0/admin/serviceAnnouncement/messages?$top={Top}` | Home | `Category`, `Service`, `MajorChangeOnly` |
| `Get-PurviewConditionalAccessPolicy` | `/msgraph/beta/identity/conditionalAccess/policies` | Permissions | `DisplayName`, `State` |

The Insider Risk commands use the connected tenant when you omit `-TenantId`. They return `TenantId`, `Aggregates`, `Count` and `Raw`. The connector command returns one page with `Connectors`, `HasNext`, `Total` and `Raw`. For these three commands, `-Raw` returns the original response.

The Graph commands return one record per match. Each includes the source record in `Raw`. Use `-Raw` to return just the matching source records. Text filters accept wildcards, and `-Service` matches any service listed on a message. Policy `-State` accepts `enabled`, `disabled` or `enabledForReportingButNotEnforced`.

Graph continuations must stay on the same collection and API version. Repeated or invalid links fail the read. SKU, role and policy reads allow up to 1,000 pages. Announcements request 50 messages per page by default (`-Top` accepts 1–100) and read one page by default (`-MaxPages` accepts 1–20). Filters apply only to the pages read, so a filtered result can be empty even when later pages contain matches.

## Compliance Manager

Each getter sends one POST to `https://purview.microsoft.com` with the JSON body `{"pageSize": n}`. Supply `-TenantId` to route to a specific tenant.

| Cmdlet | Path | Page size default and range | Local filters |
| --- | --- | --- | --- |
| `Get-PurviewComplianceManagerAssessment` | `/apiproxy/cpm/v1.0/Assessments/List` | 100, 1–500 | `Name`, `RegulationName`, `GroupName` |
| `Get-PurviewComplianceManagerImprovementAction` | `/apiproxy/cpm/v1.0/ImprovementActions/List` | 500, 1–1000 | `Title`, `ServiceName`, `ActionStatus`, `ForAssessment` (work list only) |

The service returned HTTP 200 and a JSON array from each endpoint during route verification. Assessment records included `name`, `groupName`, `groupId`, `productId`, `productName`, `regulationId`, `regulationName`, and `templateId`. Improvement action records included `id`, `title`, `serviceId`, `serviceName`, `score`, `maxScore`, `actionStatus`, and `AssignedTo`.

### Compliance Manager page size

`-PageSize` sets the requested size. It does not cap the rows returned by either command. The commands apply local filters to the entire response. To limit displayed results, pipe the filtered output to `Select-Object -First 25`. This leaves the size of the network response unchanged.

On 2026-12-31, requests for 1 and 25 improvement actions each returned the same set of 499 distinct IDs in the lab. Requests for 1 and 25 assessments each returned three rows. These observations do not establish tenant-wide completeness.

All 499 actions had integer scores between zero and their respective maximum scores. In a separate request with the default size, the 499 rows contained six distinct `actionStatus` values and one shared nonblank `AssignedTo` string. The string alone did not establish who owned the actions. The first action and its first assessment detail did not expose a separate test status field.

### Improvement action work list

In 0.4.0 development, use `-WorkListSize` (1–1000) to cap the local projection after filtering. It cannot be combined with `-Raw`.

```powershell
$list = Get-PurviewComplianceManagerImprovementAction -ActionStatus FailedHighRisk -WorkListSize 10
$list | Select-Object ResponseCount, MatchedCount, OmittedCount
$list.Records
```

`ResponseCount` counts actions in this single response. `MatchedCount` counts all local matches. `OmittedCount` counts matches beyond the limit. Zero omitted matches says nothing about actions outside the response or the caller's visibility.

`Records` is an array in service order with only `Id`, `Title`, `ServiceName`, `ActionStatus` and `AssignedTo`. GUIDs are normalized. Missing, null and all-zero assignment IDs become null. A populated assignment ID is not resolved to a person. The work list requires HTTP 200 and an array with unique nonzero action GUIDs, nonblank text fields and valid assignment IDs where present. Invalid rows fail the entire read, even outside the selection.

In the lab, all 499 actions in the native response had the zero assignment GUID. The 30 visible rows showed “Not assigned”. A separate module read found no top-level last-update field in any of the 499 rows. The work list reports the service action status without inferring a test date or deadline.

### Filter improvement actions by assessment

In 0.4.0 development, select one assessment by its `Id`. Check that the name identifies exactly one assessment before requesting actions.

```powershell
$selected = @(Get-PurviewComplianceManagerAssessment -Name 'Pilot' -ErrorAction Stop)
if ($selected.Count -ne 1) { throw 'Choose one assessment.' }
$list = Get-PurviewComplianceManagerImprovementAction -ForAssessment $selected[0].Id -WorkListSize 10 -ErrorAction Stop
$list | Select-Object ResponseCount, MatchedCount, OmittedCount
$list.Records
```

`-ForAssessment` requires a nonzero GUID and `-WorkListSize`. The action command makes one request and checks each action’s `AssessmentDetails` locally before applying the display limit. You can combine it with title, service and status filters. An empty array matches nothing. A missing or malformed array, an invalid assessment GUID or a duplicate GUID within one action stops the entire work list. A zero match count cannot establish that an assessment exists or that the caller has access to it.

In a lab response, 499 actions had 656 links to three visible assessments. Of those actions, 150 belonged to more than one assessment. Each filtered list matched the action IDs from a separate response (445, 170 and 41 matches). A ten-row limit on the 41 matches returned ten and reported 31 omitted. Summing the three match counts would count some actions more than once.

## Purview Ucc Admin API

These commands POST to `/apiproxy/admin/Beta/{tenantId}/InvokeCommand` with `x-servicetype: Ucc` and `x-clientpkgversion`. The request body contains `CmdletInput.CmdletName` and includes `CmdletInput.Parameters` for writes. Read filters run locally.

| Cmdlet | Admin command | Referer path | Client page | Local filters |
| --- | --- | --- | --- | --- |
| `Get-PurviewEDiscoveryCaseAdmin` | `Get-eDiscoveryCaseAdmin` | `/ediscovery` | `ediscovery@scc` | `Identity` |
| `Add-PurviewEDiscoveryCaseAdmin` | `Add-eDiscoveryCaseAdmin` | `/ediscovery` | `ediscovery@scc` | |
| `Remove-PurviewEDiscoveryCaseAdmin` | `Remove-eDiscoveryCaseAdmin` | `/ediscovery` | `ediscovery@scc` | |
| `Get-PurviewCaseHoldRule` | `Get-CaseHoldRule` | `/ediscovery` | `eDiscovery` | `Identity`, `Name`, `Policy` |
| `Get-PurviewDeviceTenantPolicy` | `Get-DeviceTenantPolicy` | `/informationprotection` | `InformationProtection` | `Identity`, `Name` |
| `New-PurviewDeviceTenantPolicy` | `New-DeviceTenantPolicy` | `/informationprotection` | `InformationProtection` | |
| `Set-PurviewDeviceTenantPolicy` | `Set-DeviceTenantPolicy` | `/informationprotection` | `InformationProtection` | |
| `Remove-PurviewDeviceTenantPolicy` | `Remove-DeviceTenantPolicy` | `/informationprotection` | `InformationProtection` | |
| `Get-PurviewDeviceConfigurationPolicy` | `Get-DeviceConfigurationPolicy` | `/informationprotection` | `InformationProtection` | `Identity`, `Name` |
| `New-PurviewDeviceConfigurationPolicy` | `New-DeviceConfigurationPolicy` | `/informationprotection` | `InformationProtection` | |
| `Set-PurviewDeviceConfigurationPolicy` | `Set-DeviceConfigurationPolicy` | `/informationprotection` | `InformationProtection` | |
| `Remove-PurviewDeviceConfigurationPolicy` | `Remove-DeviceConfigurationPolicy` | `/informationprotection` | `InformationProtection` | |
| `New-PurviewDlpSensitiveInformationTypeRulePackage` | `New-DlpSensitiveInformationTypeRulePackage` | `/dataclassification/classifiers` | `Classifiers` | |
| `Set-PurviewDlpSensitiveInformationTypeRulePackage` | `Set-DlpSensitiveInformationTypeRulePackage` | `/dataclassification/classifiers` | `Classifiers` | |
| `Remove-PurviewDlpSensitiveInformationTypeRulePackage` | `Remove-DlpSensitiveInformationTypeRulePackage` | `/dataclassification/classifiers` | `Classifiers` | |
| `New-PurviewRetentionEvent` | `New-ComplianceRetentionEvent` | `/recordsmanagement/events` | `RecordsManagement` | |
| `Remove-PurviewRetentionEvent` | `Remove-ComplianceRetentionEvent` | `/recordsmanagement/events` | `RecordsManagement` | |

Add or remove a single eDiscovery case administrator with `-User` or pipe a record from the getter. The getter recognizes user IDs, user principal names, and primary SMTP addresses. Both writes accept `-AdditionalParameters`, support `-WhatIf` and `-Confirm`, and verify the acknowledgement before returning any `-Raw` output. Removal has high confirmation impact. For an addition, choose `-PassThru` instead of `-Raw` to confirm the administrator in up to three reads. Use `Update-PurviewEDiscoveryCaseAdmin` only to replace the entire list.

The case hold rule getter recognizes `RuleId` as an identity and matches `Policy` against the policy name and identifier fields. These getters returned HTTP 200 during verification.

| Case hold cmdlet | Admin command | Referer path | Client page |
| --- | --- | --- | --- |
| `New-PurviewCaseHoldRule` | `New-CaseHoldRule` | `/ediscovery` | `eDiscovery` |
| `Set-PurviewCaseHoldRule` | `Set-CaseHoldRule` | `/ediscovery` | `eDiscovery` |
| `Remove-PurviewCaseHoldRule` | `Remove-CaseHoldRule` | `/ediscovery` | `eDiscovery` |

Create a rule with `-Name` and `-Policy`. Create and update support `-ContentMatchQuery`, `-Disabled`, and `-AdditionalParameters`. Update and remove accept `-Identity`, `-Name`, or records piped from `Get-PurviewCaseHoldRule`. All three mutators support `-WhatIf` and `-Confirm`. With `-PassThru`, create and update use up to three reads to verify a unique rule and check its parent policy against available ownership information.

Device policy creation takes `-Name`. Both policy types support `-Comment` and `-AdditionalParameters` on creation and update, and configuration policies also support `-Enabled`. Updates and removals take `-Identity`, `-Name`, or records piped from the corresponding getter. The mutators verify the write acknowledgement and support `-WhatIf` and `-Confirm`. With `-PassThru`, create and update make up to three reads through the corresponding getter to verify a unique result.

Supply rule package bytes with `-FileData` on create and update. The request sends the bytes as base64. The update identifies the package using the file contents. Create and update with `-PassThru` verify the package through the existing sensitive information types getter.

Create a retention event with `-Name` and `-EventType`, and optionally supply `-EventDateTime` and `-AssetIdQuery`. With `-PassThru`, creation verifies the event through the Data Insights retention event getter. Both removal cmdlets accept `-Identity`, `-Name`, or a record piped from the corresponding getter.

## Entra role paging

`Get-PurviewEntraRole` posts an empty filter to `/api/m365/platform/permissions/GetAll`. For each additional page it sends the returned `PagingContext` alongside the filter. The command buffers roles before filtering and fails without returning partial results if the continuation is missing, repeats, or requires more than 50 pages.

## Exchange Admin API

These commands use the same Admin API URL and include `x-clientpkgversion`. Exchange requests omit `x-servicetype`, including headers inherited from the session.

| Cmdlet | Admin command | Referer path | Client page | Local filters |
| --- | --- | --- | --- | --- |
| `Get-PurviewManagementRole` | `Get-ManagementRole` | `/settings/purviewpermissions` | `purviewpermissions@permission` | `Identity`, `RoleType` |
| `New-PurviewManagementRole` | `New-ManagementRole` | `/settings/purviewpermissions` | `purviewpermissions@permission` | |
| `Remove-PurviewManagementRole` | `Remove-ManagementRole` | `/settings/purviewpermissions` | `purviewpermissions@permission` | |
| `Get-PurviewManagementRoleAssignment` | `Get-ManagementRoleAssignment` | `/permissions` | `Permissions` | `Identity`, `Name`, `Role`, `RoleAssignee` |
| `New-PurviewManagementRoleAssignment` | `New-ManagementRoleAssignment` | `/permissions` | `Permissions` | |
| `Set-PurviewManagementRoleAssignment` | `Set-ManagementRoleAssignment` | `/permissions` | `Permissions` | |
| `Remove-PurviewManagementRoleAssignment` | `Remove-ManagementRoleAssignment` | `/permissions` | `Permissions` | |
| `Get-PurviewRoleAssignmentPolicy` | `Get-RoleAssignmentPolicy` | `/permissions` | `Permissions` | `Identity`, `Name` |
| `New-PurviewRoleAssignmentPolicy` | `New-RoleAssignmentPolicy` | `/permissions` | `Permissions` | |
| `Set-PurviewRoleAssignmentPolicy` | `Set-RoleAssignmentPolicy` | `/permissions` | `Permissions` | |
| `Remove-PurviewRoleAssignmentPolicy` | `Remove-RoleAssignmentPolicy` | `/permissions` | `Permissions` | |
| `Get-PurviewTransportRule` | `Get-TransportRule` | `/mailflow/rules` | `MailFlowRules` | `Identity`, `Name`, `State`, `Mode` |
| `New-PurviewTransportRule` | `New-TransportRule` | `/mailflow/rules` | `MailFlowRules` | |
| `Set-PurviewTransportRule` | `Set-TransportRule` | `/mailflow/rules` | `MailFlowRules` | |
| `Enable-PurviewTransportRule` | `Enable-TransportRule` | `/mailflow/rules` | `MailFlowRules` | |
| `Disable-PurviewTransportRule` | `Disable-TransportRule` | `/mailflow/rules` | `MailFlowRules` | |
| `Remove-PurviewTransportRule` | `Remove-TransportRule` | `/mailflow/rules` | `MailFlowRules` | |
| `Get-PurviewOrganizationConfig` | `Get-OrganizationConfig` | `/settings` | `Settings` | |
| `Set-PurviewOrganizationConfig` | `Set-OrganizationConfig` | `/settings` | `Settings` | |
| `Get-PurviewAcceptedDomain` | `Get-AcceptedDomain` | `/mailflow/accepteddomains` | `AcceptedDomains` | `Identity`, `Name`, `DomainName` |
| `New-PurviewAcceptedDomain` | `New-AcceptedDomain` | `/mailflow/accepteddomains` | `AcceptedDomains` | |
| `Set-PurviewAcceptedDomain` | `Set-AcceptedDomain` | `/mailflow/accepteddomains` | `AcceptedDomains` | |
| `Remove-PurviewAcceptedDomain` | `Remove-AcceptedDomain` | `/mailflow/accepteddomains` | `AcceptedDomains` | |
| `Get-PurviewRemoteDomain` | `Get-RemoteDomain` | `/mailflow/remotedomains` | `RemoteDomains` | `Identity`, `Name`, `DomainName` |
| `New-PurviewRemoteDomain` | `New-RemoteDomain` | `/mailflow/remotedomains` | `RemoteDomains` | |
| `Set-PurviewRemoteDomain` | `Set-RemoteDomain` | `/mailflow/remotedomains` | `RemoteDomains` | |
| `Remove-PurviewRemoteDomain` | `Remove-RemoteDomain` | `/mailflow/remotedomains` | `RemoteDomains` | |
| `Get-PurviewInboundConnector` | `Get-InboundConnector` | `/mailflow/connectors` | `Connectors` | `Identity`, `Name` |
| `New-PurviewInboundConnector` | `New-InboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Set-PurviewInboundConnector` | `Set-InboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Remove-PurviewInboundConnector` | `Remove-InboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Get-PurviewOutboundConnector` | `Get-OutboundConnector` | `/mailflow/connectors` | `Connectors` | `Identity`, `Name` |
| `New-PurviewOutboundConnector` | `New-OutboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Set-PurviewOutboundConnector` | `Set-OutboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Remove-PurviewOutboundConnector` | `Remove-OutboundConnector` | `/mailflow/connectors` | `Connectors` | |
| `Get-PurviewTransportJournalingConfig` | `Get-TransportConfig` | `/datagovernance/journaling` | `Journaling` | |
| `Set-PurviewTransportJournalingConfig` | `Set-TransportConfig` | `/datagovernance/journaling` | `Journaling` | |
| `Set-PurviewAdminAuditLogConfig` | `Set-AdminAuditLogConfig` | `/audit` | `Audit` | |

Create a transport rule with `-Name` and optional `-Enabled`. Create and update accept `-Priority`, `-Mode`, `-Comments` and additional conditions or actions through `-AdditionalParameters`. Update requires at least one change. Target existing rules by identity, canonical name or records piped from `Get-PurviewTransportRule`. All five writes support `-WhatIf` and `-Confirm`. Except for removal, `-PassThru` makes up to three reads to verify a unique rule. Enable and disable also verify the requested state.

Create inbound and outbound connectors with `-Name` and an optional `-ConnectorType` of `OnPremises` or `Partner`. Inbound connectors accept sender domains, IP addresses, and certificate restrictions. Outbound connectors accept recipient domains, smart hosts, MX routing, and TLS settings. Create remote domains with both `-Name` and `-DomainName`. Use `Set-PurviewRemoteDomain` to configure automatic replies, forwarding, delivery reports, and TNEF.

Create accepted domains with `-Name` and `-DomainName`. On create or update, `-DomainType` accepts `Authoritative`, `InternalRelay`, or `ExternalRelay`. Use `Set-PurviewAcceptedDomain` to select the default domain with `-MakeDefault` or set `-MatchSubDomains` and `-OutboundOnly` to `$true` or `$false`.

For updates and removals, specify `-Identity` or pipe records from the corresponding getter. The getter validates the entire collection before applying filters. Piped records prefer assigned identifiers over display names. An explicit GUID must match an assigned identifier. On update, `-Name` renames the selected record. Supply at least one update field or a nonempty `-AdditionalParameters` hashtable. Additional parameters cannot override typed parameters, object identity, or request controls.

All twelve connector and domain writes support `-WhatIf` and `-Confirm`. Removal has high confirmation impact. Each write validates the acknowledgement, including any returned identity, even when output is suppressed. Use `-Raw` to return the validated response with its original envelope or array shape. On create and update, `-PassThru` makes up to three reads to verify a unique record. Choose only one output mode.

Create a custom management role with `-Name`, a required `-Parent` role, and an optional `-Description`. Remove a role by `-Identity` or pipe the getter into `Remove-PurviewManagementRole`. Removal has high confirmation impact. Specify `-Recurse` to include child roles.

The service returned 218 management role assignments and one role assignment policy during route verification. The role assignee filter matches `RoleAssignee` or `RoleAssigneeName`.

Create a management role assignment with `-Role` and exactly one assignee. Specify it with `-User`, `-SecurityGroup`, `-Policy`, or a supported assignee key in `-AdditionalParameters`. Supply `-Name` to choose the assignment name. An assignment created with a server-generated name requires an assigned identifier in the write acknowledgement. Removal takes `-Identity`, `-Name`, or records piped from `Get-PurviewManagementRoleAssignment`. To update an assignment, supply `-Identity` or pipe a record into `Set-PurviewManagementRoleAssignment`. Use `-Name` to rename it, `-Enabled` to change its state, or set a write scope with `-CustomRecipientWriteScope`, `-CustomConfigWriteScope`, `-RecipientRelativeWriteScope`, `-ExclusiveRecipientWriteScope`, or `-ExclusiveConfigWriteScope`. All three writes verify acknowledgements and support `-WhatIf` and `-Confirm`. Creation and update accept `-PassThru`.

Update the organization with `-AuditDisabled`, `-MailTipsAllTipsEnabled`, `-MailTipsExternalRecipientsTipsEnabled`, `-MailTipsGroupMetricsEnabled`, `-OAuth2ClientProfileEnabled`, or `-SendFromAliasEnabled` using Boolean values. Supply an integer for `-MailTipsLargeAudienceThreshold`.

Role creation and removal, assignment updates, and organization updates accept `-AdditionalParameters`, `-WhatIf`, and `-Confirm`. Updates require at least one setting. Each command validates the write acknowledgement even when output is suppressed. Use `-Raw` to return that response in its original shape. For creation and updates, use `-PassThru` instead to verify one matching record through the corresponding getter in up to three reads.

`Get-PurviewTransportJournalingConfig` reads the transport configuration independently of journal rules. `Set-PurviewTransportJournalingConfig` sends the supplied fields in `CmdletInput.Parameters`. Supply `-JournalingReportNdrTo`, `-VoicemailJournalingEnabled`, or a nonempty `-AdditionalParameters` hashtable. The setter supports `-WhatIf` and `-Confirm`. With `-PassThru`, it uses up to three `Get-TransportConfig` reads to confirm a unique configuration record. It verifies the supplied journaling settings, compares identity fields returned by both the write and the readback, and checks the active connection throughout the operation.

The role assignment policy mutators create policies with `-Name` and optional `-Description`, `-Roles`, and `-IsDefault`. Update accepts `-Description` and `-IsDefault`. Update and remove take `-Identity`, `-Name`, or a record from the policy getter. Create and update accept `-AdditionalParameters` and can verify the result through the policy getter with `-PassThru`.

Set audit logging with `-UnifiedAuditLogIngestionEnabled`, `-AdminAuditLogEnabled`, `-AdminAuditLogAgeLimit`, or `-AdditionalParameters`. With `-PassThru`, the setter uses the Exchange `Get-AdminAuditLogConfig` command at `/audit` to confirm the supplied typed settings. The audit, rule package, role assignment policy, and retention event mutators support `-WhatIf` and `-Confirm`, verify write acknowledgements, and make at most three verification reads when `-PassThru` is specified.

All getters combine supplied filters using exact, case-insensitive string comparisons. Use `-Raw` on its own to preserve the response shape, including an empty or single-item JSON array.
