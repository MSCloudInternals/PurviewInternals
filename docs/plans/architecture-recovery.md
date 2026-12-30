# PowerShell architecture recovery

Baseline [8129f9b](https://github.com/MSCloudInternals/PurviewInternals/tree/8129f9b). The first PR established the checks without changing shipped code. The record below covers the seven recovery steps. Feature development, signing and publication remain separate.

| Step | Reviewed changes |
| --- | --- |
| 1. Ownership checks | [#201](https://github.com/MSCloudInternals/PurviewInternals/pull/201) |
| 2. Audit dispatch and ownership | [#202](https://github.com/MSCloudInternals/PurviewInternals/pull/202), [#203](https://github.com/MSCloudInternals/PurviewInternals/pull/203) |
| 3. Reader-selected decoding and headers | [#204](https://github.com/MSCloudInternals/PurviewInternals/pull/204), [#205](https://github.com/MSCloudInternals/PurviewInternals/pull/205), [#206](https://github.com/MSCloudInternals/PurviewInternals/pull/206), [#207](https://github.com/MSCloudInternals/PurviewInternals/pull/207), [#208](https://github.com/MSCloudInternals/PurviewInternals/pull/208), [#209](https://github.com/MSCloudInternals/PurviewInternals/pull/209), [#210](https://github.com/MSCloudInternals/PurviewInternals/pull/210) |
| 4. Records management headers | [#211](https://github.com/MSCloudInternals/PurviewInternals/pull/211) |
| 5. Admin readback and write rejection | [#212](https://github.com/MSCloudInternals/PurviewInternals/pull/212), [#213](https://github.com/MSCloudInternals/PurviewInternals/pull/213), [#214](https://github.com/MSCloudInternals/PurviewInternals/pull/214) |
| 6. DLP confirmation guards | [#215](https://github.com/MSCloudInternals/PurviewInternals/pull/215) |
| 7. Unused predicate and Admin checks | [#216](https://github.com/MSCloudInternals/PurviewInternals/pull/216), [#217](https://github.com/MSCloudInternals/PurviewInternals/pull/217) |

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

Treat registered route names (including computed -Name) as data. Check literal ReadbackGetter arguments and hashtable entries separately from remote ReadbackCmdlet values and configuration flags. The two interpolated getter expressions in ComplianceAdmin are pinned to their builders. Step 5 records the seven resolved targets.

The route checks cover PortalTransport and the Portal, Proxy, Page, Service and SessionWeb request files. Inspect comparisons and method calls on `$Name`, `$Service`, `$route.name` and `$routeName`, and switches over these selectors. String casts and parentheses around selectors and getter literals preserve the check. Boolean presence checks are allowed. Treat a literal Name as a profile decision when the table includes Path and StatusCode or the name identifies a registered route. Pin the dispatch surface, caller and decision form. Generic method and HTTP status switches remain valid. Review arbitrary variable aliases, lookup tables, string construction and changes inside a retained branch by hand. The ownership test pins `Invoke-PurviewAdminApiCommand` to its file so a move cannot silently disable the `$CmdletName` checks. Allow `$CmdletName -like 'Get-*'` in the Admin command to distinguish reads from writes. Reject command-specific comparisons, method calls on that selector and switches over it.

The selector check is scoped to transport. Review resource-specific decisions in `ComplianceAdmin.ps1` and `DlpCompliance.ps1` separately, including singleton acknowledgements, assignment principals and target matching. Review computed targets, type methods, indirect side effects, payload semantics and all changed exceptions manually. Extend fixtures before adopting new invocation conventions. Keep checks independent of Git history and avoid whole-file exemptions. Require a positive control for each restriction.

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
- Trace changes to the computed getters built by Get-PurviewAdminResourceChange and Get-PurviewMailFlowChange in ComplianceAdmin.ps1. Exercise every affected noun/resource through the actual callback before renaming a target. Literal getter checks alone cannot establish this.
- In the connection review, inventory writes to session, identity, token cache, header ownership, epoch and revision state. Test direct assignments, alias mutation and disconnect cleanup before restricting writers. Keep independently owned sessions isolated. Audit release and MCP uses outside the module before any retirement.

## Migration order and exit evidence

Proceed in order, one family per PR. Preserve independent checks when consolidating. Retire the corresponding exception and add a regression against restoring it in the same PR.


### 1. Checks first

Run `./tests/pester.ps1 -Path tests/general/ArchitectureGuardrails.Tests.ps1 -Output Normal` and the full offline suite. Verify the module, build and manifest diff is empty. Require independent review of both fixture results and guard logic. No tenant calls are needed.

### 2. Audit pilot

PR #201 established the ownership checks. PR #202 (`b7db35e`) added the first-page and continuation destination checks before the ownership change. The two audit readers now choose the event request ID or history response options. The dispatcher forwards only explicitly bound options. The proxy retains independent event validation and shares `Assert-PurviewAuditReadConnection` with the public reader. Job lookup and event-page parsing live in `AuditSearch.ps1`. The lookup still calls the public history getter under its existing exception.

#### Migration criteria and original baseline

Move job resolution and event-page interpretation from `DomainRecords.ps1` into audit ownership. Trace `Get-PurviewAuditSearchJob` and `Get-PurviewAuditSearchEvent` through `Find-PurviewAuditSearchJob` and its public history getter. Preserve pinned reads across binding, paging and refresh. Move selection for `GetAuditRecords` and `GetAuditLogSearch` out of `Invoke-PurviewRegisteredRoute`.

At baseline, the proxy checked the event URI including the query and rechecked the active session. History checked method, origin and path only with a nonempty continuation token. The first history page lacked that guard. After #202 the proxy checks the prepared GET, exact URI, absence of a body and expected session for both history paths. Continuations use an isolated session copy. Test both pages, a changed registry surface and refresh drift through public commands.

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

New, Set, Enable and Disable each need one unfiltered raw `Get-JournalRule` read. The public getter adds a transport configuration request and the default Admin cmdlet readback would add an identity filter. The callbacks compare identity after reading. Keep the four single-call callbacks until another operation needs this exact contract.

### 5. Admin write verification

`New-PurviewComplianceSearchAction` supplies the getter filters and expected SearchName, Action and ActionType fields. With `-PassThru`, the public getter filters on SearchName and either Action or ActionType. The shared check permits missing or blank fields on the acknowledgement and returned candidates, but every populated field must agree. The command selects named identity matching so a missing textual Identity can be corroborated by Name. An assigned GUID still requires GUID evidence. The shared change helper owns dispatch, retries and comparison.

Preserve the shared single write, bounded readback, redacted errors and uncertain outcomes. Test conflicting search/action pairs, missing IDs and stale readback in `ComplianceCaseAndSearchActionCrud.Tests.ps1` and `AuditRetentionAndComplianceSearch.Tests.ps1`.

| Mode | Why the existing check stays |
| --- | --- |
| Audit configuration | The singleton acknowledgement needs validation even without PassThru. Keep its sparse-field and identity checks. |
| Transport journaling | The unfiltered singleton read corroborates name and textual identity. A filtered identity lookup would change the request. |
| Retention changes | Adding or removing locations requires distribution detail and comparison of the requested location changes. Keep that pairing intact. |
| File-plan subcategory | The parent must agree across acknowledgement and readback. Matching a child name alone is insufficient. |
| Mail flow and Admin resources | Keep the computed public getters and their resource-specific evidence. The seven `Get-Purview` suffixes are `AcceptedDomain`, `InboundConnector`, `OutboundConnector`, `RemoteDomain`, `EDiscoveryCaseAdmin`, `ManagementRole` and `ManagementRoleAssignment`. Exercise the corresponding callback before changing any noun. |

The Admin and mail-flow callback tests exercise readback through `-PassThru`. See `AdminApiCrudCompletions.Tests.ps1`, `AcceptedDomainCrudAndCoercionSweep.Tests.ps1` and `MailFlowConnectorAndRemoteDomainCrud.Tests.ps1`.

### 6. DLP and reporting

All six DLP policy and rule writers use `Get-PurviewConnectionRevisionGuard` before confirmation. The compliance guard uses the same epoch and revision snapshot and separately decides whether to track the active tenant. A replacement session can have the same tenant. The six writers pin both references with and without a tenant override. The native confirmation test replaces the session under the same tenant during rule removal and requires zero writes.

Default DLP policy and rule filters compare identifier text using ordinal, case-insensitive equality. Scoped DLP rule lookups, auto-label policy lookups and policy reports also match equivalent formats of assigned GUIDs. Keep the braced GUID cases in `PurviewDlpCompliancePolicy.Tests.ps1` and `PolicyReport.Tests.ps1` when changing these filters.

Keep the envelope count contracts separate in `DomainRecords.ps1`. Reports accept -1 for an unknown envelope count. Counts on individual report rows must be nonnegative when present. Strict scoped and rule inventories accept -1 only in `TotalResultCount`. Validate all rows before emitting results so malformed later rows produce no partial output.

On the local development branch `feature/040-dlp-policy-map` at `9b4b44b`, the original map and a scratch version with the row converter local to the public command each passed 158 tests. Both kept shared membership validation, one inventory read, one status read and bounded policy reads. They rejected ambiguous parents without partial output and distinguished unmatched rules from empty policies. Prefer the local converter at integration because only the map constructs these rows. The development branch remains separate.

### 7. Remaining ownership review

At baseline, 364 public commands reached 256 private helpers from multiple roots and 14 from one. Two helpers had no literal public path. The manifest still matches all 364 public commands. The repeat scan found 259 private helpers reached from multiple roots, 13 from one and one without a literal public path. The 109 computed command sites remain a manual review boundary.

Retain `Invoke-PurviewBrowserContextRequest` for the internal retained-profile capability described in [the usage reference](../usage-reference.md). It owns a browser process and profile lifetime. Profile locking, disconnect and cleanup have direct synthetic coverage. There is no literal public caller or MCP dependency. Revisit with the retained-profile lifecycle. The removed `Test-PurviewPhoneSignInRemoteNgcChallengeSent` predicate had no callers. The challenge can start without `Entropy`, as covered by the RemoteNGC case in `PurviewAuthenticationHardening.Tests.ps1`. Using that predicate to decide when to start would change the flow.

Review shared operations by mode when changing a family. Keep the Admin checks in step 5, including singleton evidence for organization settings and target matching for retention labels addressed without a GUID. Graph pagination keeps the collection-specific version and row checks together. Conditional access uses the beta path. Sites require an ID, while administrative units can fall back to a display name when the ID is null. Recheck these constraints before extending the collection list.

## Single-root review queue at the baseline

To repeat the screen, use PowerShell `Parser.ParseFile` on both function trees recursively so the UTF-8 byte order mark on the phone sign-in script is handled correctly. Index script-level definitions case-insensitively, then walk literal CommandAst names recursively through both public and private definitions from each public filename with a visited set per root. Include nested script blocks and count a reachable helper once per root. Reconcile the result with manifest exports and inspect local shadowing, aliases and dynamic targets separately.

The initial screen left 109 computed command sites for manual interpretation, including repeated calls to local script blocks. Count only function bodies, excluding the import-time page profile script block. The following groups account for all 14 single-root helpers. Names omit the Purview prefix.

| Root | Operations | Decision |
| --- | --- | --- |
| Get-AuditSearchEvent | ConvertFrom-AuditEventPage | Keep the wire parser independently testable under audit ownership. |
| Get-DlpComplianceRule | Get-ScopedDlpRule, Get-DlpRuleGuid, Assert-DlpRuleParent | Keep membership validation cohesive. Policy mapping needs the same parent and rule validation. Scoped membership joins normalize assigned GUIDs and reject conflicting parents. Keep the same checks when integrating the map. |
| Get-RetentionPolicy | Get-RetentionLocationAssessment, Assert-RetentionDetailIdentity, Get-RetentionPolicyName, Get-RetentionBindingMatch, Resolve-RetentionScope, Test-RetentionLiteral | Keep location semantics together. Alias and exception matching establish scope. Detail reads still require exact identity. |
| Set-EndpointDlpPrinterGroup, Set-RemovableMediaGroup | ConvertTo-PrinterRecord, ConvertTo-RemovableMediaRecord | Share property bag access. Both accept friendly names. Printers also accept printer flags and default `usbPrinter` based on USB identifiers. Keep replacement checks separate. |
| Get-NodocSpecCandidate | Get-SpecCandidateArtifactPath | Keep both artifact paths covered by the staged import test. Revisit if packaging changes. |
| Get-RecordsManagementSetting | Get-SpoPolicyHeader | Removed in step 4 after comparing the four requests. |

The four authentication validation profiles in `Set-PurviewConnectionSettingsCore` record GetCachedRoles, GetSpaAuthCode and GetToken on success and in the optional probe catch. Keep these separate from route decisions. Revisit them with session ownership and verify validation results for success and failure before moving either path.

## Registered-route decisions

All named decisions in `Invoke-PurviewRegisteredRoute` have been retired. The catalog overview reader requests array preservation from the Service adapter. Its HTTP tests cover zero, one and multiple hits and reject a singleton array around the envelope. Keep the dispatcher's route exception list empty.

To check the guard against real regressions, replace only the dispatcher definition in the final syntax tree with each historical version. The guard reported 10 named decisions after #202, then 8, 7, 6, 4, 1 and 0 after #203 through #208. Repeating the check with the Admin command found four command comparisons before #210, three after it, one after #213 and none after #214.

## Related transport work in steps 3 and 5

- The eDiscovery reader requests name restoration explicitly. The public REST command retains its historical path match for eDiscovery cases. Passing the same address through `-Uri` keeps standard date decoding. Proxy raw responses bypass decoding. Admin requests validate and decode JSON before returning a raw HTTP response. The compliance case, search and search action readers explicitly request name restoration through the Admin API. Retain `Restore-PurviewJsonName` to preserve timestamp-like identities. A paired check at baseline and after #213 preserved all six identity fields as text and kept creation dates typed in nested `ResultData` arrays with zero, one and two rows. Recheck raw and decoded reads before changing the decoder.
- JIT writes supply their own rejection error ID. The 26 policy configuration callers share one endpoint write operation that supplies Origin and the policy rejection ID. The three non-default settings pages pass their setting IDs explicitly. In Invoke-PurviewAdminApiCommand.Tests.ps1 verify headers, redacted error IDs, explicit rejection versus uncertain dispatch, successful empty response and one write only.
- Test refresh and disconnect during token acquisition before changing cache ownership.

### State and exceptions

Portal transport installs the active session, headers, identity and revision. Installing a new connection clears the retained profile and token cache. Refresh updates headers and connection metadata. Identity lookup updates connection metadata. Authentication manages the retained profile and token cache. Disconnect invalidates both epoch and revision and clears the active state. The session request helper owns request frames and header isolation. Recheck direct assignments and mutation through references before restricting writers.

Authentication owns five direct HTTP calls in `AuthCommon.ps1` for Graph identity, isolated requests and tenant discovery. Service and session request handlers own one each. Before moving any of these seven calls, check request destinations, header isolation and error handling for that owner.

Keep the four refresh calls, three connection lookups and Service token lookup in the connection review. Moving them requires equivalent session and tenant drift checks. The token owner must retain the resource and service keys, fingerprint checks, defensive copies, five-minute margin and cache reference check at insertion. Audit owns the ninth call until a shared history read preserves failed-job redaction, cursor isolation and dispatch checks. The four initializers and four validation profiles retain the review triggers above. No registered-route exceptions remain.

## Verification results

For each PR from #201 through #217, the merge tree matched the reviewed commit. The reviewed tree at `3c87d19` merged as `2d835b3`. Both hosted PowerShell suites (7.6.6 and 7.7.0) passed. Locally, PowerShell 7.6.6 on Linux passed 5,355 tests and skipped the eight Windows signature cases. Windows signature verification passed on #216. The subsequent guardrail change left the module, build and MCP trees unchanged. The unsigned consolidated module staged, verified and imported. All 192 MCP tests passed. The installed package passed the synthetic SSO check and completed 100 synthetic operations without signing in. No live tenant, signing or publication was involved.

## Reproduce the first gate

Use PowerShell 7.6.6 and 7.7.0 with Pester 6.2.0 and PSScriptAnalyzer 1.25.0. Run the Git comparisons against the original baseline and the first merged change. Run Pester from the repository root of the revision under test.

```powershell
git diff --check 8129f9b 4cd6c3f
git diff --exit-code 8129f9b 4cd6c3f -- PurviewInternals build mcp
pwsh -NoProfile -File tests/pester.ps1 -Path tests/general/ArchitectureGuardrails.Tests.ps1 -Output Normal
pwsh -NoProfile -File tests/pester.ps1 -Output Normal
```

Each command must exit successfully. The hosted jobs use the checked-out tree. The two Git comparisons require a clone containing both commits.

## Verification and stop conditions

The implementer records the base, head, focused tests, deliberate failure and outcome. An independent reviewer traces the changed mode and confirms the nearest alternative was considered.

The maintainer records the merged PR and remaining exceptions here after each wave. Recheck changed heads. For runtime work compare identical synthetic inputs on base and candidate, including errors and request counts. Run the full suite and stage, verify and import the consolidated module.

The release builder matches the exact development body of `Get-PurviewReleaseMetadataPath` in `PortalTransport.ps1`. Coordinate any move with `build/Stage-PurviewRelease.ps1`. For any moved code used by the MCP fixture, check both the flat copy list in `mcp/tests/fixtures/module-inputs.json` and the loader and stubs in `FakePurview.psm1`. Check basename collisions. The audit pilot added AuditSearch.ps1 to the fixture. Keep that file in both the copy list and loader. The selector in `.github/offline-inputs.py` uses this list and can skip a new function file. Prove selection with a change to that file alone, then run selector tests, MCP tests and installed smoke for affected paths.

For service-dependent changes, obtain authorization for paired lab checks, verify identity before reads, compare with portal evidence, disconnect and record only sanitized counts, field names and outcomes. Keep unverified behavior open.

Stop on an unexplained caller, broadened exception, changed observable contract or failed independent check. Split or revert the affected change and rerun both structural and behavioral tests. Close recovery when all seven steps, the single-root queue and both unresolved paths have recorded decisions, retired exceptions cannot return undetected, remaining exceptions have an owner and review trigger, and the final build and parity evidence agree.
