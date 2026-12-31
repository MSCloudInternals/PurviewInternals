# PurviewInternals roadmap

**Starting point** · [0.1.0](https://www.powershellgallery.com/packages/PurviewInternals/0.1.0) · [Portal coverage by solution](portal-coverage.md) · [Open verification work](../TODO.md)

Version **0.2.0** introduces [audit job lookup](usage-reference.md#look-up-an-existing-audit-search-job), [paged events for completed jobs](usage-reference.md#read-events-from-a-completed-audit-search), [bounded Activity Explorer reports](usage-reference.md#activity-explorer-paging) and [DLP policy status](usage-reference.md#check-dlp-policy-status).

The 0.3.0 [DLP rule lookup](usage-reference.md#verify-rules-for-one-dlp-policy) verifies membership for one policy GUID even when inventory lacks parent IDs. Populated alert correlation remains open.

The next priorities are identifying alerts that need attention and showing where sensitive data is concentrated.

This is a proposed sequence. Milestones describe user outcomes and can ship in smaller releases. A feature on the list still needs a supported path through the portal session. Dates, command names and Microsoft preview capabilities can change.

## First milestone · Alerts, audit events and sensitive data

| Order | Deliverable | Acceptance test |
| --- | --- | --- |
| 1 | List DLP alert instances by time range, severity and status. Retrieve one alert by ID and link it to a policy and rule when IDs are available. | Reconcile a populated window with the portal. Test two pages, a terminal page, an empty window and a restricted account. Preserve an alert when its original rule is gone. Omit matched content. |
| 2 | Read an existing audit job by ID, then page through its events. Keep the current history and summary commands compatible. | Show that a completed job with zero events differs from a pending, failed or expired job. Reconcile a populated job with the portal export using the same UTC range and deduplicate by stable event identity. |
| 3 | Retrieve Data Explorer counts by classification, workload and location. Extend Activity Explorer navigation where supported. | Compare a label and a sensitive information type with the same portal filters and reporting timestamp. With list-only access, return authorized aggregates without fetching file contents. |

The [DLP policy status view](usage-reference.md#check-dlp-policy-status) starts the policy impact milestone. [Portal comparisons](portal-coverage.md#dlp-policy-sync-status) cover completed and in-progress sync. In the development checkout, [single-policy diagnostics](usage-reference.md#read-one-dlp-policy-by-guid) read distribution and simulation fields by GUID. One [expired simulation](portal-coverage.md#expired-dlp-simulation) had zero item counts in Admin detail and null counts in inventory. A [single-site comparison](portal-coverage.md#sharepoint-policy-scope-comparison) traced configured scope across 12 policies. One included auto-label policy reported a distribution error. A separate [DLP exclusion check](portal-coverage.md#explicit-dlp-sharepoint-exclusion) confirmed that an explicit site exception took precedence over `All` on a disabled policy. The affected location for the auto-label error, populated simulation matches and effective enforcement remain unverified.

**0.3.0 · Policy impact and diagnostics.** [Retention location lookup](usage-reference.md#sensitivity-labels-and-retention) checks configured Exchange, SharePoint and OneDrive bindings. The [aggregate inventory views](portal-coverage.md#aggregate-policy-inventory) add auto-label `-Status` and DLP `-WithDiagnostics`. [Endpoint DLP network share inventory](usage-reference.md#endpoint-dlp-network-share-groups) lists groups and paths. Populated simulation results, distribution failures, per-location outcomes and effective enforcement still need evidence.

**0.3.1 · Policy reporting and settings reliability.** The [source changes](../CHANGELOG.md#031---policy-reporting-and-settings-reliability) tighten incomplete response handling, improve GUID matching and protect network share settings during replacement writes. The remaining portal evidence requirements still apply.

**0.4.0 · In development.** The [DLP policy map](usage-reference.md#map-dlp-rules-to-policies) traces rules to policies and shows distribution status.

Activity Explorer now summarizes records [by activity](usage-reference.md#activity-explorer-counts-by-activity) or [by workload](usage-reference.md#activity-explorer-workload-counts). Both summaries matched independent counts of the [same responses](portal-coverage.md#activity-explorer-paging). The workload totals also matched the portal for one verified window. DLP alerts still need a populated example. Data Explorer returned counts for three classification types with List Viewer assigned.

**Evidence and remaining work**

- **DLP alerts.** The [Standard tab comparison](portal-coverage.md#dlp-alerts-standard-tab) confirmed how the portal sends severity and status filters on an empty list. The native page also showed an access failure for a restricted account. Capture a populated Standard list and one detail response with the same synthetic alert ID. Verify matching rows for each filter and record paging fields, role, license and any Defender handoff.
- **Audit events.** The event reader [rejected an active search and returned zero rows after it succeeded](portal-coverage.md#audit-job-state-and-zero-results). After the reader preserved interior spaces in continuation tokens, [portal comparison](portal-coverage.md#investigation-coverage) matched all 1,838 distinct record IDs across 13 pages. For a separate two-event job, [CSV reconciliation](portal-coverage.md#audit-csv-comparison) matched both IDs. Job history showed the export status change from null to `Completed`.
- **Data Explorer.** [Selected portal counts](portal-coverage.md#data-explorer-aggregates) matched the same responses for sensitive info types, sensitivity labels and trainable classifiers. The 0.4.0 [aggregate reader](usage-reference.md#data-explorer-classification-counts) returns IDs, counts, optional workload breakdowns and snapshots for one type per call. Five workload keys matched the portal data sources. The [SharePoint root comparison](portal-coverage.md#data-explorer-sharepoint-locations) matched selected names and location counts. The [location reader](usage-reference.md#data-explorer-sharepoint-locations) [matched four site rows and preserved each classification snapshot](portal-coverage.md#sharepoint-location-snapshot-comparison) in terminal SharePoint root comparisons. [Replaying the portal responses](portal-coverage.md#data-explorer-snapshot-comparison) preserved each type’s timestamp and all 51 ID and count pairs for labels and sensitive info types. Verify paging, the time displayed in the portal and populated retention labels.
- **Activity Explorer.** [Paging checks](portal-coverage.md#activity-explorer-paging) showed that a short page can have a continuation. One run contained a repeated ID. Offline tests for [bounded reports](usage-reference.md#activity-explorer-paging) cover short pages, truncation and repeated identities. For the same UTC bounds and all activities, the portal and module each counted 36 endpoint rows and 4 Copilot rows. A terminal page alone cannot establish source completeness.

## Subsequent milestones

| Order | Admin question | Scope | Evidence that closes the milestone |
| --- | --- | --- | --- |
| 2 · Policy impact | Which controls apply here, and would a proposed policy affect the intended locations? | DLP and auto-labeling simulation results, deployment failures, retention lookup, endpoint setting gaps and policy dependencies. | Trace one supported location from assignment through exclusions to observed status. Mark unresolved scope or unavailable simulation data explicitly. |
| 3 · Investigations | Who can access this case, what is pending and what failed? | eDiscovery membership, holds, searches, review sets and process status. Then Insider Risk and Communication Compliance queues, followed by Data Security Investigations. | Compare two cases with different access. Reconcile pending and failed operations without retrieving messages, evidence or document bodies. |
| 4 · Data and AI exposure | Which objectives, agents, apps and assets account for reported risk? | Current DSPM objectives, AI observability, asset inventory, assessments, remediation status, Security Copilot agent configuration and metered usage. | Reconcile one objective with its underlying inventory. Distinguish classic views from current DSPM, and unavailable licensing from zero activity. No paid jobs start during discovery. |
| 5 · Compliance operations | What is overdue, unassigned or unhealthy? | Disposition queues, retention events, Compliance Manager action ownership and tests, barrier reports, connector failures, permissions and usage. | Produce a bounded work list with owner, status, last update and source ID where supplied. Demonstrate partial visibility without claiming tenant-wide completeness. |
| 6 · Governance | Can a data owner trace a product to its assets and latest scans? | Unified Catalog domains, glossary, products and quality, then Data Map sources, scan runs, classifications and lineage. | Trace one visible product to an asset and scan. Confirm account and collection boundaries with restricted access. Keep governance optional for Microsoft 365 administrators. |

## Work to carry through every milestone

- **Reliability.** Finish the [outstanding sign-in, tenant switching, pagination and role checks](../TODO.md). Keep service failures, lack of access, unknown values, empty results and incomplete inventories distinct. Exercise real continuation where a suitable dataset exists and label fixture-only coverage.
- **PowerShell first.** Extend a command when the resource and output contract are the same. Add a new noun when the resource has its own identity, as with audit events versus jobs. Preserve pipeline identities, help, examples and existing defaults.
- **Authentication.** Keep the existing portal workflow usable without requiring new Microsoft Graph permissions, app registration or a separate SDK login. Document a dependency or handoff when the portal cannot provide an operation.
- **Writes.** Promote one reversible operation at a time after its read path is reliable. Test validation, meaningful `-WhatIf`, a single dispatch, independent readback and restoration on disposable resources. Stop if an existing field cannot be preserved. Treat exports, billable runs, enforcement changes and permanent deletion as separate decisions.
- **MCP.** Add read-only summaries after PowerShell contracts settle. Use bounded results, explicit truncation and the same account and tenant checks. Exclude raw evidence and content. A new PowerShell command does not automatically need an MCP tool.
- **Release.** Check affected suites, update the coverage table, ship examples and changelog entries, and verify installation of the signed Gallery package. Retain the [release procedure](release-signing.md).

## Keeping the roadmap current

At each release, compare the [portal navigation](https://learn.microsoft.com/en-us/purview/purview-portal) and [Microsoft release notes](https://learn.microsoft.com/en-us/purview/whats-new) with the [coverage table](portal-coverage.md). Track each proposed operation separately. Record the module version, tested permission and license context, command, validation result and remaining limits. Promote a task only after a matching portal comparison. Keep customer identifiers and payloads out of public evidence.

[Pre-release milestones and engineering history](pre-release-roadmap.md) · [Qualification notes](../build/purview-browser-qualification.md) · [Command reference](usage-reference.md)
