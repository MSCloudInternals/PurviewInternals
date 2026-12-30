# PowerShell architecture recovery

Baseline [8129f9b](https://github.com/MSCloudInternals/PurviewInternals/tree/8129f9b). The first change adds tests and this plan only. Later rows are proposals for separately reviewed changes. Keep feature development, signing and publication separate.

## What healthy means

A maintainer can trace a command from parameter binding through confirmation to the exact request, response, error and side effects it owns. Moving one feature does not require teaching a shared dispatcher another feature name. A change to a shared operation has evidence for every affected contract. File and caller totals are diagnostics only.

| Owner | Responsibilities and allowed dependencies |
| --- | --- |
| Public command in `functions/` | Own binding, pipeline targets, ShouldProcess, feature choices, unique routes and payloads, output and error policy. Compose feature operations and existing transports. Keep short unique logic here. |
| Feature in `internal/functions/` | Group cohesive operations by resource. Call shared primitives and transport for reads and writes. Keep projections pure. Public commands compose independent policy domains. |
| Shared primitives | Validate supplied data or perform a stable conversion. Do not infer a feature from a parameter combination. Keep contract differences visible at the caller. |
| Transport and connection | Resolve registered paths, pin sessions and tenants, enforce destination and header constraints at dispatch, perform HTTP and preserve response fidelity requested by callers. Feature owners select routes and interpretation. |
| State and packaging | State owners enforce isolation, expiry, refresh and invalidation. Features identify affected views. Preserve registry path and modification-time invalidation. Build owns source-to-release transformations. |

### Decision record for each change

Record these in the change description or a linked design note. Review each operation and mode separately, including branches inside heavily shared helpers.

1. Identify responsibility, file, allowed dependencies and actual independent callers. Trace literal calls, qualified names, aliases, splats, callback strings, script blocks, workers, build, MCP and compatibility paths. A logger, test, recursive call or possible path alone cannot establish reuse.
2. Compare the closest private helper, repeated public code and a short command-local version. Choose retain, reuse, extend, consolidate, inline or remove. Name the duplication removed or the invariant that justifies an isolated worker or single caller. Explain why the nearest alternative loses behavior or clarity. Avoid adding speculative switches.
3. Compare binding and omission vs explicit null, output type and enumeration, raw and error streams, redaction, partial output, confirmation, write count, retries, cache keys, Force and expiry, tenant/session drift and resource lifetime. Mark irrelevant dimensions explicitly.
4. Identify before/after consumers and explain each lost edge. An unresolved path blocks retirement. Supply a failing old placement, passing legitimate placement and behavioral evidence. A changed digest or an edited exception list alone proves none of these.

## First PR · offline checks

Extend the existing Pester architecture suite. Run the same PowerShell AST checks against the actual module and parsed in-memory examples. Report source, operation and reason. Keep filename/export, approved verb, analyzer and public HTTP checks intact. The existing offline workflow selects `tests/general` and `tests/assets` and runs the full suite on both supported CI engines.

| Reject | Accept |
| --- | --- |
| Missing literal Purview target after removal, duplicate owner or conditional module definition | New cohesive feature file, ordinary inline parameter signature and correctly scoped local function |
| Cross-domain calls and direct, computed or public-getter calls from PolicyReport | Pure projection using its known validators and local functions |
| New named route decisions in PortalTransport and moved or duplicated legacy exceptions | Caller-owned route selection and generic forwarding |
| Missing literal readback getter | Existing dynamic getter strings and script-block readbacks |

This first gate targets known failure shapes. Review computed targets, type methods, indirect side effects, payload semantics and all changed exceptions manually. Extend fixtures before adopting new invocation conventions. Keep checks independent of Git history and avoid whole-file exemptions. Require a positive control for each restriction. A new helper with one consumer gets design review, never an automatic rejection.

### Purview-specific boundaries

- Pin the nine existing direct internal calls to public commands by caller and target. RequestHeader, Proxy, Page and Portal refresh through Update-PurviewConnectionSettings. RegisteredRoute, Resolve-PurviewInsiderRiskTenantId and Assert-PurviewAuditReadConnection use Get-PurviewConnection. Service uses Get-PurviewAccessToken. Find-PurviewAuditSearchJob uses Get-PurviewAuditSearchResult. Preserve refresh, session identity and token lifetime until drift tests permit moving shared connection mechanics inward. Revisit the history getter during the audit pilot. Reject new direct upward edges.
- Check for unexpected import-time statements and file-level using directives in function scripts. Preserve the page profile assignment in Get-PurviewPageHeader and the frame, private header and weak owner initializers in Invoke-PurviewSessionWebRequest. Revisit those exceptions only with import-order and header isolation tests.
- In step 5, trace the computed getters built by Get-PurviewAdminResourceChange and Get-PurviewMailFlowChange in ComplianceAdmin.ps1. Exercise every affected noun/resource through the actual callback before renaming a target. Literal getter checks alone cannot establish this.
- In the connection review, inventory writes to session, identity, token cache, header ownership, epoch and revision state. Test direct assignments, alias mutation and disconnect cleanup before restricting writers. Keep independently owned sessions isolated. Audit release and MCP uses outside the module before any retirement.

## Migration order and exit evidence

Proceed in order, one family per PR. Preserve independent checks when consolidating. Retire the corresponding exception and add a regression against restoring it in the same PR.

1. **Checks first.** Run `./tests/pester.ps1 -Path tests/general/ArchitectureGuardrails.Tests.ps1 -Output Normal` and the full offline suite. Verify the module, build and manifest diff is empty. Require independent review of both fixture results and guard logic. No tenant calls are needed.
2. **Audit pilot.** Move job resolution and event-page interpretation from `DomainRecords.ps1` into audit ownership. Trace `Get-PurviewAuditSearchJob` and `Get-PurviewAuditSearchEvent` through `Find-PurviewAuditSearchJob` and its public history getter. Preserve pinned reads across binding, paging and refresh. Move selection for `GetAuditRecords` and `GetAuditLogSearch` out of `Invoke-PurviewRegisteredRoute`. Keep the independent last-mile checks in `Invoke-PurviewProxyRequest` until a replacement validates method, exact origin/path, request GUID, fixed query, continuation header isolation and session immediately before send. Never derive both expected and actual destination from the same mutable input. Mutate each independently in the audit event and history suites. Require zero wrong-target requests, opaque token preservation, duplicate job rejection and no partial success on repeated cursors or page limits.
3. **Other registered routes.** Retire the temporary dispatch decisions below individually. Replay native headers, singleton arrays, empty and malformed bodies, HTTP failures, duplicate JSON names, opaque dates and raw responses. Verify unaffected sibling routes. Add a placement check for each migrated responsibility before removing its exception.
4. **Thin wrappers and repeated reads.** Compare `Get-PurviewSpoPolicyHeader` with direct `Get-PurviewPortalRequestHeader` in its sole caller `Get-PurviewRecordsManagementSetting`. Preserve referer, client page, request context and omitted arguments. Compare the identical raw JournalRule callbacks in New, Set, Enable and Disable with the existing Admin read operation. Share only a pinned raw read if it removes meaningful duplication. The public getter also reads transport configuration. In `JournalRuleCrud.Tests.ps1` check exact request counts, array shape, identity, drift and zero writes under WhatIf.
5. **Admin write verification.** Start with `New-PurviewComplianceSearchAction`, the only supplier of ReadbackSearchName and ReadbackSearchAction. Trace acknowledgement, ID selection, callback dispatch and final evidence together in `Invoke-PurviewComplianceAdminChange`. Move search-specific decisions to the feature. Preserve the shared single write, bounded readback, redacted errors and uncertain outcomes. Test conflicting search/action pairs, missing IDs and stale readback in `ComplianceCaseAndSearchActionCrud.Tests.ps1` and `AuditRetentionAndComplianceSearch.Tests.ps1`. Then review singleton audit and transport configurations, retention locations, file-plan parent checks and mail-flow evidence separately. Keep unrelated modes unchanged in each PR.
6. **DLP and reporting.** Compare the six policy/rule New, Set and Remove epoch/revision snapshots with `Get-PurviewComplianceConnectionGuard`. Its active tenant tracking depends on TenantId and TrackActiveTenant. Exercise omitted and explicit tenant, same-tenant session replacement, revision change during confirmation and drift during readback. Preserve exact inventory matching versus normalized report GUIDs, strict counts and zero output on malformed later rows. Before integrating the development policy map, retain shared scoped membership validation and compare the map-only projection with a command-local version. Test one inventory read, one status read, bounded per-policy reads, ambiguous parents and unresolved rows.
7. **Remaining ownership review.** Recompute reachability on the implementation base. At the baseline 364 public roots reached 256 private helpers from multiple roots and 14 from one. Two had no literal root. Trace `Invoke-PurviewBrowserContextRequest` and `Test-PurviewPhoneSignInRemoteNgcChallengeSent` through browser, authentication, test, packaging and compatibility paths before deciding their fate. Review single-root and multi-mode operations by family. Record explicit retention reasons or retire proven unused code with negative caller fixtures. Preserve intentional protocol boundaries.

### Single-root review queue at the baseline

To repeat the screen, parse both function trees recursively, index script-level definitions case-insensitively, then walk literal CommandAst names from each public filename with a visited set per root. Include nested script blocks and count a reachable helper once per root. Reconcile the result with manifest exports and inspect local shadowing, aliases and dynamic targets separately. The initial screen left 109 computed command sites for manual interpretation, including repeated calls to local script blocks. The following groups account for all 14 single-root helpers. Names omit the Purview prefix.

| Root | Operations | Decision to test |
| --- | --- | --- |
| Get-AuditSearchEvent | ConvertFrom-AuditEventPage | Keep the wire parser independently testable under audit ownership. |
| Get-DlpComplianceRule | Get-ScopedDlpRule, Get-DlpRuleGuid, Assert-DlpRuleParent | Keep membership validation cohesive. Recheck actual reuse when adding policy mapping. |
| Get-RetentionPolicy | Get-RetentionLocationAssessment, Assert-RetentionDetailIdentity, Get-RetentionPolicyName, Get-RetentionBindingMatch, Resolve-RetentionScope, Test-RetentionLiteral | Keep location semantics together. Compare aliases, exceptions and exact detail identity before simplifying any layer. |
| Set-EndpointDlpPrinterGroup, Set-RemovableMediaGroup | ConvertTo-PrinterRecord, ConvertTo-RemovableMediaRecord | Compare record shapes and replacement safety. Keep separate where defaults or validation differ. |
| Get-NodocSpecCandidate | Get-SpecCandidateArtifactPath | Retain until build/Test-PurviewReleaseImport.ps1 also verifies the replacement alongside Get-PurviewSurfaceRegistryPath. |
| Get-RecordsManagementSetting | Get-SpoPolicyHeader | Test the direct header builder in step 4. |

### Temporary registered-route decisions

All entries are in `PortalTransport.ps1`, inside `Invoke-PurviewRegisteredRoute`. Freeze each named decision until its owning feature can pass the indicated checks. Never expand an exception to the surrounding file.

| Route | Reason to retain temporarily | Retirement proof |
| --- | --- | --- |
| GetAuditRecords, GetAuditLogSearch | Request binding and opaque continuation values | Audit pilot above |
| GetMipSavedQueries | Native Content Explorer page context | Equivalent method, headers, session and raw response |
| GetPurviewClassificationType | Hashtable, date strings and array shape | Compare property casing, dates and empty/singleton lists |
| GetDlpSetting, GetCopilotDataShareSettings | Opaque dates | Timestamp-shaped values survive typed and raw reads |
| GetAuditEnabled, GetPurviewDeviceOnboardingPackage, GetPurviewDeviceOffboardingPackage | Detect malformed singleton arrays | Reject invalid shapes without flattening |
| GetPurviewCatalogOverview | Service array enumeration | Preserve zero, one and many elements |

## Verification and stop conditions

The implementer records the base, head, focused tests, deliberate failure and outcome. An independent reviewer traces the changed mode and confirms the nearest alternative was considered. The maintainer records the merged PR and remaining exceptions here after each wave. Recheck changed heads. For runtime work compare identical synthetic inputs on base and candidate, including errors and request counts. Run the full suite and stage, verify and import the consolidated module. The release builder matches the exact development body of `Get-PurviewReleaseMetadataPath` in `PortalTransport.ps1`. Coordinate any move with `build/Stage-PurviewRelease.ps1`. Check MCP fixture inclusion and installed smoke for affected paths.

For service-dependent changes, obtain authorization for paired lab checks, verify identity before reads, compare with portal evidence, disconnect and record only sanitized counts, field names and outcomes. Keep unverified behavior open. Stop on an unexplained caller, broadened exception, changed observable contract or failed independent check. Split or revert the affected change and rerun both structural and behavioral tests. Close recovery when each family has a decision, retired exceptions cannot return undetected, remaining exceptions have an owner and review trigger, and the final build and parity evidence agree.
