# PowerShell architecture recovery

Baseline [8129f9b](https://github.com/MSCloudInternals/PurviewInternals/tree/8129f9b). The plan commit precedes the checks. The first PR includes both and leaves shipped code unchanged. Begin retiring exceptions only after those checks land. Later rows are proposals for separately reviewed changes. Keep feature development, signing and publication separate.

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
| Missing literal PowerShell command target named Verb-Purview… after removal, duplicate owner or conditional module definition | New cohesive feature file, ordinary inline parameter signature and correctly scoped local function |
| Cross-domain calls and direct, computed or public-getter calls from PolicyReport | Pure projection using its known validators and local functions |
| New named route decisions in PortalTransport and moved or duplicated legacy exceptions | Caller-owned route selection and generic forwarding |
| Missing literal readback getter | Existing dynamic getter strings and script-block readbacks |

Reject scoped declarations at every depth and explicit file-level named blocks. Function-level named blocks remain valid. PolicyReport can sort, filter and project records with Sort-Object, Where-Object, Select-Object, ForEach-Object and Write-Output. Check nested commands independently. Review semantic purity manually.

Resolve unqualified calls against unconditional local definitions in the same block or an earlier begin block. A process block can run zero times. Conditional bindings need review because the checker cannot prove which branches execute. Use module-relative paths for ownership. Public commands may never directly invoke the HTTP commands checked here. The scanner recognizes Invoke-WebRequest, Invoke-RestMethod, iwr, irm, curl, wget and Start-BitsTransfer. It also flags runtime alias creation, Invoke-Expression and dynamic dot sourcing.

Treat registered route names (including computed -Name) as data. Check literal ReadbackGetter arguments and hashtable entries separately from remote ReadbackCmdlet values and configuration flags. The two interpolated getter expressions in ComplianceAdmin are pinned to their builders. Step 5 must still validate the resulting targets.

The route checks cover PortalTransport and the Portal, Proxy, Page, Service and SessionWeb request files. Inspect comparisons and method calls on `$Name`, `$Service`, `$route.name` and `$routeName`, and switches over these selectors. String casts and parentheses around selectors and getter literals preserve the check. Boolean presence checks are allowed. Treat a literal Name as a profile decision when the table includes Path and StatusCode or the name identifies a registered route. Pin the dispatch surface, caller and decision form. Generic method and HTTP status switches remain valid. Review arbitrary variable aliases, lookup tables, string construction and changes inside a retained branch by hand. The same checks cover `Invoke-PurviewAdminApiCommand.ps1` and the `$CmdletName` selector. Allow `$CmdletName -like 'Get-*'` in the Admin command to distinguish reads from writes. Reject command-specific comparisons, method calls on that selector and switches over it.

This first gate targets known failure shapes. Review computed targets, type methods, indirect side effects, payload semantics and all changed exceptions manually. Extend fixtures before adopting new invocation conventions. Keep checks independent of Git history and avoid whole-file exemptions. Require a positive control for each restriction.

A new helper with one consumer gets design review, never an automatic rejection.

### Purview-specific boundaries

Pin these nine literal calls from internal functions to public commands. Reject new direct calls in that direction. Public-to-public composition and MCP bridge calls are outside this rule. Check them separately before retirement.

| Internal file | Calling function | Public target |
| --- | --- | --- |
| PortalTransport.ps1 | Get-PurviewPortalRequestHeader | Update-PurviewConnectionSettings |
| Invoke-PurviewProxyRequest.ps1 | Invoke-PurviewProxyRequest | Update-PurviewConnectionSettings |
| Invoke-PurviewPageRequest.ps1 | Invoke-PurviewPageRequest | Update-PurviewConnectionSettings |
| Invoke-PurviewPortalRequest.ps1 | Invoke-PurviewPortalRequest | Update-PurviewConnectionSettings |
| PortalTransport.ps1 | Invoke-PurviewRegisteredRoute | Get-PurviewConnection |
| DomainRecords.ps1 | Resolve-PurviewInsiderRiskTenantId | Get-PurviewConnection |
| DomainRecords.ps1 | Assert-PurviewAuditReadConnection | Get-PurviewConnection |
| Invoke-PurviewServiceRequest.ps1 | Invoke-PurviewServiceRequest | Get-PurviewAccessToken |
| AuditSearch.ps1 | Find-PurviewAuditSearchJob | Get-PurviewAuditSearchResult |

Preserve refresh, session identity and token lifetime until drift tests permit moving shared connection mechanics inward.


- Check for unexpected import-time statements and file-level using directives in function scripts. Preserve the page profile assignment in Get-PurviewPageHeader and the frame, private header and weak owner initializers in Invoke-PurviewSessionWebRequest. Revisit those exceptions only with import-order and header isolation tests.
- In step 5, trace the computed getters built by Get-PurviewAdminResourceChange and Get-PurviewMailFlowChange in ComplianceAdmin.ps1. Exercise every affected noun/resource through the actual callback before renaming a target. Literal getter checks alone cannot establish this.
- In the connection review, inventory writes to session, identity, token cache, header ownership, epoch and revision state. Test direct assignments, alias mutation and disconnect cleanup before restricting writers. Keep independently owned sessions isolated. Audit release and MCP uses outside the module before any retirement.

## Migration order and exit evidence

Proceed in order, one family per PR. Preserve independent checks when consolidating. Retire the corresponding exception and add a regression against restoring it in the same PR.


### 1. Checks first

Run `./tests/pester.ps1 -Path tests/general/ArchitectureGuardrails.Tests.ps1 -Output Normal` and the full offline suite. Verify the module, build and manifest diff is empty. Require independent review of both fixture results and guard logic. No tenant calls are needed.

### 2. Audit pilot

PR #201 established the ownership checks. PR #202 (`b7db35e`) added the first-page and continuation destination checks before the ownership change. The two audit readers now choose the event request ID or history response options. The dispatcher forwards only explicitly bound options. The proxy retains independent event validation and shares `Assert-PurviewAuditReadConnection` with the public reader. Job lookup and event-page parsing live in `AuditSearch.ps1`. The lookup still calls the public history getter under its existing exception.

#### Migration criteria and original baseline

Move job resolution and event-page interpretation from `DomainRecords.ps1` into audit ownership. Trace `Get-PurviewAuditSearchJob` and `Get-PurviewAuditSearchEvent` through `Find-PurviewAuditSearchJob` and its public history getter. Preserve pinned reads across binding, paging and refresh. Move selection for `GetAuditRecords` and `GetAuditLogSearch` out of `Invoke-PurviewRegisteredRoute`.

Record baseline and proposed hardening separately. The proxy binds the event URI including the query and rechecks the active session. History checks method, origin and path only with a nonempty continuation token. The first history page lacks that token guard. Route surface selection happens earlier. Characterize first page, continuation, changed registry surface and refresh drift through public commands. If a new refusal is needed, land that behavior change separately before the move.

Keep the independent last-mile checks in `Invoke-PurviewProxyRequest` until a replacement validates method, exact origin/path, request GUID, fixed query, continuation header isolation and session immediately before send. Freeze the expected method, destination, job request ID and session from the independently verified job and contract before dispatch. Compare with the actual outgoing HTTP request, headers and session after preparation. Preserve the redacted IOException on history lookup failure.

Mutate each independently in the audit event and history suites. Require zero wrong-target requests, opaque token preservation, duplicate job rejection and no partial success on repeated cursors or page limits.

### 3. Other registered routes

PR #203 moved audit ownership and retained the public history getter so job lookup uses the same paging and redaction contract. The saved-query reader shares registry path expansion with the dispatcher and calls the Content Explorer page adapter directly. Its public tests cover the GET, tenant headers, session, response shape and restoration after failure.

First add public-to-mocked-HTTP coverage. Then replace placement-specific assertions in `Invoke-PurviewRegisteredRoute.Tests.ps1` and `Get-PurviewAuditSearchEvent.Tests.ps1` as each route moves, including the audit pilot.

Keep generic option-forwarding and independent final dispatch tests. Replay native headers, singleton arrays, empty and malformed bodies, HTTP failures, duplicate JSON names, opaque dates and raw responses. Verify unaffected sibling routes. Exercise Get-PurviewMipSavedQuery, Get-PurviewClassificationType, Get-PurviewCopilotDataShareSetting, Get-PurviewDevicePackage, Get-PurviewCatalogOverview and Get-PurviewAuditSearchHistory test suites plus Get-PurviewCmdlets for settings. Add a placement check for each migrated responsibility before removing its exception.

The classification type reader requests ordered dictionaries, date strings and intact arrays through the existing proxy decoder. Its tests preserve case-distinct nested keys and reject malformed definitions before emitting output.

DLP and Copilot settings readers request date strings directly. Typed and raw DLP reads preserve the original timestamp. The Windows path mutation in `Get-PurviewCmdlets.Tests.ps1` checks that `WhenChangedUTC` reaches `ConcurrencyToken` verbatim.

Audit status and both device package reads preserve arrays explicitly so their validators can reject singleton arrays containing an otherwise valid scalar.

### 4. Thin wrappers and repeated reads

The records management reader now calls `Get-PurviewPortalRequestHeader` directly. It passes the same tenant and referer and supplies the wrapper's client page explicitly. The request context default is identical. Omitted package version and session still select the connected version and active session. The public test checks headers on all four requests.

Compare the raw JournalRule callbacks side by side in New (line 70), Set (96), Enable and Disable (75 each). Each calls `Invoke-PurviewAdminApiCommand @Request -CmdletName 'Get-JournalRule' -PreserveJsonArray -ErrorAction Stop`. Compare this with the existing Admin read operation. Share only a pinned raw read if it removes meaningful duplication. The public getter also reads transport configuration. In `JournalRuleCrud.Tests.ps1` check exact request counts, array shape, identity, drift and zero writes under WhatIf.

### 5. Admin write verification

`New-PurviewComplianceSearchAction` supplies the getter filters and expected SearchName, Action and ActionType fields. Sparse responses can omit these fields, but populated values must agree on acknowledgement and readback. The command selects named identity matching so a missing textual Identity can be corroborated by Name. An assigned GUID still requires GUID evidence. The shared change helper owns dispatch, retries and comparison.

Preserve the shared single write, bounded readback, redacted errors and uncertain outcomes. Test conflicting search/action pairs, missing IDs and stale readback in `ComplianceCaseAndSearchActionCrud.Tests.ps1` and `AuditRetentionAndComplianceSearch.Tests.ps1`.

Then review singleton audit and transport configurations, retention locations, file-plan parent checks and mail-flow evidence separately. Keep unrelated modes unchanged in each PR.

### 6. DLP and reporting

Compare the six policy/rule New, Set and Remove epoch/revision snapshots with `Get-PurviewComplianceConnectionGuard`. Its active tenant tracking depends on TenantId and TrackActiveTenant. Exercise omitted and explicit tenant, same-tenant session replacement, revision change during confirmation and drift during readback. Preserve exact inventory matching versus normalized report GUIDs, unknown report counts (-1), strict scoped and rule inventory counts (-1 allowed only for TotalResultCount), and zero output on malformed later rows.

Before integrating the development policy map, retain shared scoped membership validation and compare the map-only projection with a command-local version. Test one inventory read, one status read, bounded per-policy reads, ambiguous parents and unresolved rows.

### 7. Remaining ownership review

Recompute reachability on the implementation base. At the baseline 364 public roots reached 256 private helpers from multiple roots and 14 from one. Two had no literal root. Trace `Invoke-PurviewBrowserContextRequest` and `Test-PurviewPhoneSignInRemoteNgcChallengeSent` through browser, authentication, test, packaging and compatibility paths before deciding their fate.

Review single-root and multi-mode operations by family. Record explicit retention reasons or retire proven unused code with negative caller fixtures. Preserve intentional protocol boundaries.

## Single-root review queue at the baseline

To repeat the screen, parse both function trees recursively, index script-level definitions case-insensitively, then walk literal CommandAst names recursively through both public and private definitions from each public filename with a visited set per root. Include nested script blocks and count a reachable helper once per root. Reconcile the result with manifest exports and inspect local shadowing, aliases and dynamic targets separately.

The initial screen left 109 computed command sites for manual interpretation, including repeated calls to local script blocks. Count only function bodies, excluding the import-time page profile script block. The following groups account for all 14 single-root helpers. Names omit the Purview prefix.

| Root | Operations | Decision to test |
| --- | --- | --- |
| Get-AuditSearchEvent | ConvertFrom-AuditEventPage | Keep the wire parser independently testable under audit ownership. |
| Get-DlpComplianceRule | Get-ScopedDlpRule, Get-DlpRuleGuid, Assert-DlpRuleParent | Keep membership validation cohesive. Recheck actual reuse when adding policy mapping. |
| Get-RetentionPolicy | Get-RetentionLocationAssessment, Assert-RetentionDetailIdentity, Get-RetentionPolicyName, Get-RetentionBindingMatch, Resolve-RetentionScope, Test-RetentionLiteral | Keep location semantics together. Compare aliases, exceptions and exact detail identity before simplifying any layer. |
| Set-EndpointDlpPrinterGroup, Set-RemovableMediaGroup | ConvertTo-PrinterRecord, ConvertTo-RemovableMediaRecord | Compare record shapes and replacement safety. Keep separate where defaults or validation differ. |
| Get-NodocSpecCandidate | Get-SpecCandidateArtifactPath | Retain until build/Test-PurviewReleaseImport.ps1 also verifies the replacement alongside Get-PurviewSurfaceRegistryPath. |
| Get-RecordsManagementSetting | Get-SpoPolicyHeader | Removed in step 4 after comparing the four requests. |

The four authentication validation profiles in `Set-PurviewConnectionSettingsCore` record GetCachedRoles, GetSpaAuthCode and GetToken on success and in the optional probe catch. Keep these separate from route decisions. Revisit them with session ownership and verify validation results for success and failure before moving either path.

## Registered-route decisions

All named decisions in `Invoke-PurviewRegisteredRoute` have been retired. The catalog overview reader requests array preservation from the Service adapter. Its HTTP tests cover zero, one and multiple hits and reject a singleton array around the envelope. Keep the dispatcher's route exception list empty.

## Related transport work in steps 3 and 5

- The eDiscovery reader selects name restoration through the proxy. The compliance case, search and search action readers select the same behavior through the Admin API. Retain Restore-PurviewJsonName until timestamp-like identities survive round trips while real dates keep their types. Test nested arrays and raw reads.
- JIT writes supply their own rejection error ID. The 26 policy configuration callers share one endpoint write operation that supplies Origin and the policy rejection ID. The three non-default settings pages pass their setting IDs explicitly. In Invoke-PurviewAdminApiCommand.Tests.ps1 verify headers, redacted error IDs, explicit rejection versus uncertain dispatch, successful empty response and one write only.
- For access tokens, preserve resource and service type keys, session fingerprint, the five-minute expiry margin, defensive copies and the check that the same cache still owns the result at insertion. Test refresh and disconnect during token acquisition.

## Reproduce the first gate

Use PowerShell 7.6.6 and 7.7.0 with Pester 6.2.0 and PSScriptAnalyzer 1.25.0. From the repo root, compare the head with the current integration base.

```powershell
git diff --check origin/main...HEAD
git diff --exit-code origin/main...HEAD -- PurviewInternals build mcp
pwsh -NoProfile -File tests/pester.ps1 -Path tests/general/ArchitectureGuardrails.Tests.ps1 -Output Normal
pwsh -NoProfile -File tests/pester.ps1 -Output Normal
```

Each command must exit successfully. The hosted jobs use the checked-out tree. The two Git comparisons above run in a development clone with the base ref available.

## Verification and stop conditions

The implementer records the base, head, focused tests, deliberate failure and outcome. An independent reviewer traces the changed mode and confirms the nearest alternative was considered.

The maintainer records the merged PR and remaining exceptions here after each wave. Recheck changed heads. For runtime work compare identical synthetic inputs on base and candidate, including errors and request counts. Run the full suite and stage, verify and import the consolidated module.

The release builder matches the exact development body of `Get-PurviewReleaseMetadataPath` in `PortalTransport.ps1`. Coordinate any move with `build/Stage-PurviewRelease.ps1`. For any moved code used by the MCP fixture, check both the flat copy list in `mcp/tests/fixtures/module-inputs.json` and the loader and stubs in `FakePurview.psm1`. Check basename collisions. In the audit pilot trace DomainRecords consumers and stage the new file if required. The selector in `.github/offline-inputs.py` uses this list and can skip a new function file. Prove selection with a change to that file alone, then run selector tests, MCP tests and installed smoke for affected paths.

For service-dependent changes, obtain authorization for paired lab checks, verify identity before reads, compare with portal evidence, disconnect and record only sanitized counts, field names and outcomes. Keep unverified behavior open.

Stop on an unexplained caller, broadened exception, changed observable contract or failed independent check. Split or revert the affected change and rerun both structural and behavioral tests. Close recovery when all seven steps, the single-root queue and both unresolved paths have recorded decisions, retired exceptions cannot return undetected, remaining exceptions have an owner and review trigger, and the final build and parity evidence agree.
