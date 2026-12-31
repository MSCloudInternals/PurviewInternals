# Changelog

## [0.4.0] - Unreleased

### Added

- `Get-PurviewComplianceSearch -JobRunId` returns [status and item count for one case search](docs/purview-read-endpoints.md#check-one-search-job).
- `Get-PurviewComplianceSearch -ForCase` requests [searches for a Standard case](docs/purview-read-endpoints.md#searches-for-a-standard-case) from Purview.
- `Get-PurviewComplianceCase -ForRoleGroup` lists [Standard cases associated with a role group](docs/purview-read-endpoints.md#cases-for-a-role-group).
- `Get-PurviewComplianceManagerImprovementAction -ForAssessment` filters a [bounded work list](docs/endpoints.md#filter-improvement-actions-by-assessment) by assessment GUID without an extra request.
- `Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -SharePointSite` checks [configured SharePoint scope](docs/usage-reference.md#auto-sensitivity-labeling) locally using the same policy detail read.
- `Get-PurviewAutoSensitivityLabelPolicy -AdminDetail` requests [test and distribution status](docs/usage-reference.md#auto-sensitivity-labeling) for one policy GUID when inventory leaves the test status unknown.
- `Get-PurviewDlpPolicyMap -CompareRuleState` shows [scoped and inventory rule states](docs/usage-reference.md#compare-dlp-rule-state) side by side without extra reads.
- `Get-PurviewDlpCompliancePolicy -AdminDetail -SharePointSite` checks [configured site scope](docs/usage-reference.md#check-a-sharepoint-site-against-one-dlp-policy) without extra requests.
- `Get-PurviewComplianceManagerImprovementAction -WorkListSize` returns a [bounded work list](docs/endpoints.md#improvement-action-work-list) with counts before and after filtering.

- `Get-PurviewDlpCompliancePolicy -AdminDetail` reads [distribution and simulation diagnostics](docs/usage-reference.md#read-one-dlp-policy-by-guid) for one policy GUID.
- `Get-PurviewDataExplorerLocation` returns [SharePoint site counts](docs/usage-reference.md#data-explorer-sharepoint-locations) for one populated sensitivity label, sensitive information type or trainable classifier. Use `-IncludeAggregateSnapshots` to retain the classification aggregate timestamps without another read.

- `Get-PurviewRetentionPolicy -Location` can include [policy status](docs/usage-reference.md#sensitivity-labels-and-retention) with `-IncludePolicyStatus` without extra requests.
- `Search-PurviewActivityExplorer` can group returned records [by activity](docs/usage-reference.md#activity-explorer-counts-by-activity) with `-ActivitySummary` or [by workload](docs/usage-reference.md#activity-explorer-workload-counts) with `-WorkloadSummary`. Both summaries omit individual events. Check `LimitReached` and `DuplicateRecordCount` before interpreting the totals.
- [`Get-PurviewDlpPolicyMap`](docs/usage-reference.md#map-dlp-rules-to-policies) matches scoped rules to policy distribution status and identifies empty scopes and unmatched inventory rules. Use `-IncludeRuleImmutableId` to compare verified rules with alert policy references. Use `-WithAlertPolicyId` to check the reverse link without extra requests.
- [`Get-PurviewDataExplorerAggregate`](docs/usage-reference.md#data-explorer-classification-counts) reads IDs, counts and snapshot metadata for one classification type in the active tenant. Use `-IncludeWorkloadCounts` for a per-classification breakdown in the same request.

### Fixed

- `Get-PurviewEDiscoveryRoleMapping` rejects partial HTTP responses, duplicate JSON members and malformed role or group identities before filtering.
- `Get-PurviewAlertPolicy` rejects partial responses, duplicate JSON fields and inconsistent completion metadata before applying local filters.
- Audit history requires HTTP 200 and rejects duplicate JSON fields before a partial page or conflicting job status can affect job and event lookups.
- `Get-PurviewAlertPolicy` reads a top-level `DlpRuleId` from scenario JSON even with whitespace or escaped property names. Malformed or ambiguous scenarios leave the reference null.
- Retention location lookups, DLP policy reports and auto-label status reports reject duplicate JSON fields before decoding, so conflicting page flags or counts cannot silently overwrite earlier values.
- `Get-PurviewDlpAlertInsight` rejects incomplete or multiple reports, malformed policies and rules, and alert counts that cannot be summed safely before applying local filters.
- `Get-PurviewEDiscoveryCase` now requires HTTP 200 and unique JSON field names. It rejects lists with a continuation link or an invalid or mismatched `@odata.count` before returning any cases.

## [0.3.1] - Policy reporting and settings reliability

### Fixed

- `Get-PurviewDlpCompliancePolicy -Status` now requires HTTP 200 and checks the entire inventory for incomplete results and duplicate policy GUIDs before returning any rows. Its nine output fields are unchanged. Like `-WithDiagnostics`, it ignores the contents of row-level `DistributionResults` and `ErrorMetadata`.
- Endpoint DLP settings changes stop before dispatch when network share parsing fails or drops entries. The inventory reader rejects a bare array, including a single-element array. The settings summary distinguishes unverified groups from a verified count of zero.
- Registered proxy routes retain caller options for HTTP status checks, JSON validation and preservation of arrays and date strings.

### Changed

- DLP status and diagnostics, auto-label policy lookups and scoped DLP rule lookups accept GUIDs with or without braces. DLP status also matches `ExchangeObjectId`. Default DLP policy inventory filtering is unchanged.
- `Get-PurviewRetentionPolicy -Location` now identifies each result as `PurviewPortal.RetentionPolicyLocationAssessment`. The properties are unchanged.

## [0.3.0] - Policy impact and diagnostics

### Added

- `Get-PurviewDlpComplianceRule -ScopedPolicyGuid` verifies rules for one policy against inventory and returns only `Name`, `Guid` and `Policy`. Both reads require HTTP 200. Optional `-Identity` filters verified rows and preserves literal timestamp-shaped names. The existing `-Policy` filter stays local.
- `Get-PurviewEndpointDlpNetworkShareGroup` lists network share groups and their paths with literal name and ID filters. `Get-PurviewDlpSetting` exposes `NetworkShareGroups` and a nullable `NetworkShareGroupCount` so missing data stays distinct from zero.
- `Get-PurviewAutoSensitivityLabelPolicy -Status` and `Get-PurviewDlpCompliancePolicy -WithDiagnostics` report aggregate inventory fields with optional exact identity filtering. DLP diagnostics show result and error availability without payload contents. The existing DLP status view retains its nine fields.
- `Get-PurviewRetentionPolicy -Location -Workload` assesses configured Exchange, SharePoint or OneDrive bindings for up to 100 policies. It reports exclusions, explicit matches, all-location coverage and unresolved or unsupported scopes without claiming effective enforcement.

### Changed

- Auto-label `-Status`, DLP `-WithDiagnostics` and retention `-Location` require HTTP 200 and reject partial statuses and continuation markers on envelopes and rows before emitting results. Network share reads also require HTTP 200 so partial settings cannot produce a verified group count.
- The [release build](docs/release-signing.md) combines the bootstrap and function scripts into one `PurviewInternals.psm1`. The source checkout keeps separate scripts. The module exports 364 commands.

## [0.2.0] - Audit and policy visibility

### Added

- `Get-PurviewDlpCompliancePolicy -Status` reports mode, distribution, sync and simulation states alongside nullable location counts. It supports exact identity filtering and tenant selection.
- `Search-PurviewActivityExplorer -AsPage` accepts `-MaxPages` (1–10) to buffer a report with continuation, limit status and counts of repeated and missing record identities.
- `Get-PurviewAuditSearchJob -JobId` returns one job's identifiers, status, item count and timestamps after checking all visible history for a unique match. The lookup scans up to 10 pages by default. Set `-MaxPages` from 1 to 100. If more history remains at the limit, the lookup fails.
- `Get-PurviewAuditSearchEvent -JobId` returns event metadata for a completed job on a verified connection. The default covers jobs of up to 150 events in one page. Set `-MaxPages` from 1 to 20 to read up to 3,000 events. All pages must pass count and uniqueness checks before output begins.

## [0.1.0] - 2026-12-26

### Added

- 361 public commands for administering Microsoft Purview from PowerShell 7.6 or later.
- Portal-native authentication through `Connect-PurviewPortal` using a software passkey, browser sign-in, browser-managed SSO, or an existing PowerShell web session. Use `Connect-PurviewPortalBySSO` for dedicated SSO sign-in. No separate Microsoft Graph API permission grants are required.
- Read and update Endpoint Data Loss Prevention (DLP) settings, and create, read, update, and delete DLP policies and rules.
- Inspect Information Protection settings and manage sensitivity labels, label policies, and auto-labeling policies and rules.
- Manage Data Lifecycle Management and App Retention policies and rules, eDiscovery cases and holds, audit log retention policies, mail flow rules and connectors, Information Barriers policies and segments, and role groups and membership.
- Inspect Communication Compliance policies and settings, Insider Risk Management policies and indicators, Audit search history, and Compliance Manager assessments and improvement actions.
- Optional local [read-only MCP server](mcp/README.md) with 100 tools, fail-closed response validation, bounded pagination, and strict output schemas.

### Security

- Write cmdlets use fail-closed parsing and PowerShell `ShouldProcess` for `-WhatIf` previews and confirmation. Bounded readback verifies supported changes.
