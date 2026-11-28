# PurviewInternals roadmap

Use PurviewInternals to test improvements to portal sign-in, read reliability, and maintainer tooling. Carry each proven improvement to M365Internals first, then XDRInternals. This roadmap sets the order and completion criteria. The [TODO](../TODO.md) tracks individual gaps, and the [qualification log](../build/purview-browser-qualification.md) records live observations.

## Starting evidence

The baseline is [PR #37](https://github.com/MSCloudInternals/PurviewInternals/pull/37), merged at `23dc2d3`. On the tested Purview route, the module verified the active principal and resource tenant, then used audit continuation to read a distinct second job. Earlier runs qualified warm Linux Edge profile reuse, populated device-health counts, and filtering an existing eDiscovery case by ID. Native portal pagination and cold Purview sign-in are still open. The [shared MCP lab run](https://github.com/MSCloudInternals/M365Internals/blob/727b50ad6c3e5af1e8d27f6800e73f0158cac8f7/mcp/README.md#lab-qualification) exercised an M365 passkey session and a retained Purview session on Linux.

## Milestone 1 — Reproduce the development baseline

- Pin the three repository revisions. Compare preserved pagination, session-cleanup, and read-only MCP branches with merged work and record any changes worth carrying forward.
- Support PowerShell **7.6 and later**. Set the manifest minimum to 7.6, document it, and exercise 7.6 and 7.7 in CI. Legacy 5.1 code may be removed or broken as needed. Maintenance and qualification start at 7.6.
- Run the focused and full offline suites on both installed runtimes. On `paseo-lxc`, the user-local executable runs 7.6.6 and `/usr/bin/pwsh` runs 7.7.0. Record the executable, loaded Pester version, revision, counts, and failures for each run. The focused runner pins Pester 5.7.1. PR #37's reported 362 passing focused tests are historical evidence.

**Acceptance.** The base contains PR #37, each suite passes on each supported runtime line, CI identifies the runtime under test, and all three tracks below have worktrees based on the verified revision. Keep reusable host details and pointers in Paseo shared memory. Keep milestone decisions and receipts in the repository.

### Milestone 1 receipt

Captured on `paseo-lxc` on 2026-11-28. All three local main checkouts matched the corresponding upstream main refs at capture.

| Repository | Starting revision |
| --- | --- |
| PurviewInternals | `4ed816a55d1fc6ca7bc5826d70c0afdd2dce835c` |
| M365Internals | `3ce351e7eead57463367dc21a4af4416e67592ee` |
| XDRInternals | `de6b04bb28824d8f8a8a596d52ac69347c814ccb` |

Purview's starting revision is the roadmap commit. Its parent is the verified PR #37 merge, `23dc2d3319c429d8db2a196709e633ec149d87ff`.

| Preserved Purview branch and tip | Comparison and owner |
| --- | --- |
| `nathanmcnulty-m365-admin-improvements` · `2b57be381a0fa632a32d377d23fc9b4b351598f6` | **B** owns the device and audit fixtures. Merged device reads already have a bounded `-MaxPages`, array and `value` support, and repeated-page detection. Merged audit reads already validate the page and expose single-page continuation. Adapt the preserved second-page and terminal-page fixtures where they add coverage. Revisit overlapping device IDs and repeated audit tokens if evidence calls for aggregation. Validate the proposed bandwidth flag and malware-protection version field before exposing them. Keep the merged page bound and continuation origin checks. |
| `nathanmcnulty-session-cleanup-and-preservation` · `2902990053186077d08908dadb84c7d546b72887` | **A** owns connection and service authentication follow-up. Main already has disconnect epochs, reconnect isolation, and refresh diagnostics. The unique service-request commits `b899bf6` and `2902990` add a missing-token guard and emit a validated HTTP status without including the upstream URL or error message. Main's service helper still includes those details. Carry the focused mock cases forward for a separate hardening review. **B** owns the inherited paging cases. |
| `nathanmcnulty-read-only-purview-mcp` · `16f3983affbc345abcaecaac0d3254bee158bee4` | **C** owns maintainer tooling. The preserved standalone server offers a broader fixed route catalog and mock fixtures. The merged M365 shared server at `727b50ad6c3e5af1e8d27f6800e73f0158cac8f7` already covers verified connections, isolated workers, and three qualified Purview reads. Keep the preserved allowlist and output-shaping fixtures as references for future shared catalog coverage. The Milestone 2 pilot can use M365's `PortalSurfaceRegistry.Tests.ps1` and XDR's `Test-CmdletDocumentationSync.ps1` as references. |

The initial runs at the starting revision found 362 passed, 0 failed, and 0 skipped in each focused suite with Pester 5.7.1. Both full runs loaded Pester 6.2.0 and reported 562 passed, 18 failed, and 0 skipped. Ten failures were browser fixtures, including eight unmatched filtered `Test-Path` mocks and two unmet ownership-metadata mock assertions. Eight other failures came from legacy `Assert-MockCalled` calls. The restricted sandbox also denied local TCP listeners, so the authoritative offline runs used loopback access.

The shared runner now pins Pester 5.7.1 for both suites. Pester 6 migration belongs to **C**, with **A** owning changes to browser fixtures if migration is scheduled. It does not block any track on the pinned runner. To reproduce the fixture issues, start a fresh process at the repository root and run the following using Pester 6.2.0.

```powershell
$global:testroot = Join-Path (Get-Location) tests
Import-Module ./PurviewInternals/PurviewInternals.psd1 -Force
Import-Module Pester -RequiredVersion 6.2.0
# Track A
Invoke-Pester ./tests/functions/Connect-PurviewBrowserProfileLifetime.Tests.ps1 -FullNameFilter '*publishes the correct capability after*' -Output Normal
# Track C
Invoke-Pester ./tests/functions/Get-PurviewPortalRequestHeader.Tests.ps1 -Output Normal
```

#### Verified track base

All four runs exited zero at `507e8baef0a16894a92cd8aa8ca51c397b80ccca`. Run `<executable> -NoProfile -File ./tests/pester.ps1 -Output Normal` and add `-Focused` for the focused suite. The executable paths were verified on this host.

| Executable invoked | Actual PowerShell | Suite | Loaded Pester | Passed | Failed | Skipped |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `/home/paseo/.local/bin/pwsh` | 7.6.6 | Focused | 5.7.1 | 362 | 0 | 0 |
| `/home/paseo/.local/bin/pwsh` | 7.6.6 | Full | 5.7.1 | 580 | 0 | 0 |
| `/usr/bin/pwsh` | 7.7.0 | Focused | 5.7.1 | 362 | 0 | 0 |
| `/usr/bin/pwsh` | 7.7.0 | Full | 5.7.1 | 580 | 0 | 0 |

| Track | Paseo worktree slug | Branch | Ready to start |
| --- | --- | --- | --- |
| A | `purview-track-a-sign-in` | `purview/track-a-sign-in` | Yes. Cold and warm sign-in qualification remain track work. |
| B | `purview-track-b-read-correctness` | `purview/track-b-read-correctness` | Yes. Native paging and inventory evidence remain track work. |
| C | `purview-track-c-maintainer-tooling` | `purview/track-c-maintainer-tooling` | Yes. The pilot check and stale-fixture verification remain track work. |

Each worktree starts at the exact tested SHA. The roadmap receipt is a separate documentation commit on the milestone branch.

## Milestone 2 — Run three tracks in parallel

| Track and ownership | Work | Acceptance |
| --- | --- | --- |
| A. Sign-in and identity. Own connection code and browser fixtures. | On LXC, identify an available browser and the sign-in method supported by an existing lab passkey. Start with a fresh dedicated profile. Use `Get-PurviewConnection -VerifyIdentity` before a read, then repeat from a fresh PowerShell process with the retained profile. | Record cold and warm outcomes, exact sign-in method, revision, runtime, browser, timings, both identity verdicts, and read success. The first live milestone requires a successful cold sign-in, verified principal and tenant, and a read on that same session. Track native WebAuthn and software-assisted sign-in separately. |
| B. Read correctness. Own device and audit reads and their fixtures. | Compare preserved work with current cmdlets. Test a populated second page, empty terminal page, malformed envelope, and bounded termination. Follow PR #37's native Devices visibility checklist and prepare the native audit observation. | Fixtures pass and each route lists its offline, live-module, and native-UI evidence. A visible next-page control establishes visibility only. Keep second-page device coverage open until the response and terminal behavior can be observed with sufficient inventory. |
| C. Maintainer tooling. Own build and documentation checks. | Compare M365 registry coverage and XDR generated-help checks with Purview exports, metadata, and existing tests. Pilot one missing check on a single read family. | The check passes against the current module and detects a deliberately stale fixture. Document how to reproduce both results and which parts a sibling can reuse. |

One integration owner edits the manifest, CI workflow, shared test runner, and roadmap. Track C hands CI wiring to that owner. Tracks A and B can run offline concurrently. Reserve separate times for live work using the same account or browser profile. Keep lab passkeys on their owning host. If a read needs an additional role, record the failing operation and role needed so the operator can provide it.

## Milestone 3 — Extend qualification and define release scope

1. **Platform and identity.** After A, qualify private-session sign-in, cancellation, and preservation of the active connection after failed reconnect. Use a Windows worker for native browser sign-in. Qualify Windows SSO when a supported flow is available. Exercise guest identity, resource-tenant switching, and workload overrides with an appropriate lab account. Accept each scenario against its own platform, sign-in method, expected identity, and observed session state.
2. **Read coverage.** After B, prioritize device pagination, populated Communication Compliance and Insider Risk reads, and app retention. Keep the existing eDiscovery evidence. Compare portal and Graph audit history when the same account can read both. A transport change requires evidence for portal-created job visibility, caller-required fields, filter semantics, and completeness. Record missing tenant data or permissions per case.
3. **Settings writes.** Use the qualified Endpoint DLP group operations as the reference. Start with path exclusions, then application and browser lists, followed by the remaining tenant-wide settings in the TODO. Serialize writes to the same policy configuration. Accept each approved lab operation after recording starting state, UI action, module outcome, independent read-back, and restoration. Reconcile ambiguous outcomes before retrying. Clean up lab artifacts once ownership and resulting state are confirmed.
4. **Release review.** Update help, release notes, and versioning against the evidence for each operation. Acceptance requires every promoted operation to link to its qualification and every outstanding write or data gap to have an explicit preview status.

Platform tests and read qualification can proceed independently when their accounts and profiles are separate. Write qualification can begin when the relevant identity, read-back, and restoration paths are established. Each missing role, host, or dataset blocks only the cases that depend on it.

## Milestone 4 — Transfer each proven improvement

Start this milestone per experiment as soon as Purview has a reproducible result. Other Purview tracks can continue.

1. **M365Internals.** Check the existing session-isolation and identity port and shared MCP receipt. For a remaining gap, adapt the fixture or maintainer check and exercise the normal M365 entry point. Identity work requires a live receipt from the M365 route.
2. **XDRInternals.** After the M365 result, adapt the accepted behavior to XDR's connection or documentation conventions. Run the corresponding XDR regression and qualification checks.

**Acceptance.** Record the problem, exact source revisions for all three projects, reproduction steps or fixture, observed outcomes, and adoption decision for each sibling. An already-covered behavior closes with evidence. Shared receipts contain status and results only. Omit passkey material, account and tenant identifiers, browser state, continuation values, and tenant payloads.
