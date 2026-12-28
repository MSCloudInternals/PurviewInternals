# PurviewInternals roadmap

**Starting point** · [0.1.0](https://www.powershellgallery.com/packages/PurviewInternals/0.1.0) · [Portal coverage by solution](portal-coverage.md) · [Open verification work](../TODO.md)

The next priority is helping an administrator follow a policy through to its outcome. Today you can inventory DLP policies, list audit searches and inspect classification settings. The next useful answers are **which alerts need attention, what a completed search found, and where sensitive data is concentrated**.

This is a proposed sequence. Milestones describe user outcomes and can ship in smaller releases. A feature on the list still needs a supported path through the portal session. Dates, command names and Microsoft preview capabilities can change.

## First milestone · Alerts, audit events and sensitive data

Work merged since 0.1.0 covers the [empty DLP Standard list and offline check](portal-coverage.md#dlp-alerts-standard-tab), [audit job lookup](usage-reference.md#look-up-an-existing-audit-search-job) with `Get-PurviewAuditSearchJob` and [bounded event paging](usage-reference.md#read-events-from-a-completed-audit-search) with `Get-PurviewAuditSearchEvent`. The [Data Explorer observation](portal-coverage.md#data-explorer-aggregates) documents empty responses for four classification types. Defer implementation until populated results can be verified.

[Activity Explorer paging](portal-coverage.md#activity-explorer-paging) confirmed continuation at page size 1. Three separate seven-day UTC runs at page size 50 each returned 49 records followed by 9 on the terminal page. Distinct ID counts were 58, 57 and 58. The second run had one repeat and no missing IDs. In the third run, the ID set exactly matched a single terminal page at size 100 with identical bounds.

| Order | Deliverable | Acceptance test |
| --- | --- | --- |
| 1 | List DLP alert instances by time range, severity and status. Retrieve one alert by ID and link it to a policy and rule when IDs are available. | Reconcile a populated window with the portal. Test two pages, a terminal page, an empty window and a restricted account. Preserve an alert when its original rule is gone. Omit matched content. |
| 2 | Read an existing audit job by ID, then page through its events. Keep the current history and summary commands compatible. | Show that a completed job with zero events differs from a pending, failed or expired job. Reconcile a populated job with the portal export using the same UTC range and deduplicate by stable event identity. |
| 3 | Retrieve Data Explorer counts by classification, workload and location. Extend Activity Explorer navigation where supported. | Compare a label and a sensitive information type with the same portal filters and reporting timestamp. With list-only access, return authorized aggregates without fetching file contents. |

The [DLP policy status view](usage-reference.md#check-dlp-policy-status) starts the policy impact milestone. [Portal comparisons](portal-coverage.md#dlp-policy-sync-status) cover completed and in-progress sync. Verify a failed distribution and populated simulation results before adding failure details or reporting policy impact.

**Next evidence to collect**

- **DLP alerts.** Capture a populated Standard list and one detail response with the same synthetic alert ID. Record filters, paging fields, role, license and any Defender handoff.
- **Audit events.** After the cmdlet began preserving interior ASCII spaces in continuation tokens, [live validation](portal-coverage.md#audit-investigations-and-insider-risk) matched all 1,838 record IDs across 13 portal pages. All 135 audit tests passed, including loopback tests. Reconciliation with a CSV export remains open.
- **Data Explorer.** Identify count fields, snapshot timestamps and any workload or location grouping in populated records.
- **Activity Explorer.** Offline tests for [bounded reports](usage-reference.md#activity-explorer-paging) cover short pages, truncation and repeated identities. Compare workload totals with the portal for identical UTC bounds and filters. A terminal page alone cannot establish source completeness.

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
