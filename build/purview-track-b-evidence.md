# Track B read correctness evidence

Base `507e8baef0a16894a92cd8aa8ca51c397b80ccca` is the common revision of the provisioned track worktrees. Implementation and fixtures were tested at `e429318b3165bf1cc5d9603fa2328b0e400e5a64`.

The preserved branch at `2b57be3` offered device `-All` with a short-page stop and per-machine duplicate checks. The current module bounds requests with `-MaxPages`, scans through short pages, and stops on empty responses or repeated sets of machine IDs. The service's short-page and overlap behavior remain unqualified. The preserved branch also offered audit `-All`, with aggregate output and final-page metadata. PR #37 and the current cmdlets use a caller-selected page, configurable page size, and opaque continuation. Track B keeps those contracts.

PR #37 was reviewed from merge `23dc2d3` and its checked-in qualification log. The remote PR page was unavailable. See the [browser qualification log](purview-browser-qualification.md) and [PR #37](https://github.com/MSCloudInternals/PurviewInternals/pull/37).

## Device inventory

| Evidence | Result | What unblocks the remaining observation |
| --- | --- | --- |
| Offline fixtures | Existing cases exercise a populated second page after a filtered and short first page, an empty terminal page, a page cap, repeated pages, and index overflow. Three new malformed wrapped responses on page two fail at the base and pass with validation. No partial device inventory is emitted. | A live response from a later page can corroborate the fixture envelope and the service's terminal behavior. |
| Live module | Initial route and index 1 are backed by the earlier Playwright capture. Historical populated device-health counts apply to the separate count route. Track B performed no live inventory replay. | An approved module session with both identity verdicts verified and read access to Endpoint DLP device inventory. Use a small accepted page size, a fixed lookback with more eligible devices than fit on one page, and a request cap high enough to reach a terminal response. With an accepted page size of one, at least two eligible devices are needed. Record status, response shape, counts, a distinct-page verdict, and the actual stop condition. |
| Native UI | Historical initial route capture exists. PR #37's visibility check is pending. | An identifiable, already signed-in dedicated lab window, approved expected account and current organization for comparison, visibility of Settings and Devices, and a lab window coordinated with Track A. To exercise a next-page control that appears only with overflow, the lab needs more eligible devices than the UI page size under the selected view. The historical initial request used 50. |
| Separate live device pagination | Page-two response and terminal behavior remain open. | A separate read-only window with enough eligible inventory to expose a populated second response and observe how the service ends the scan. Native paging requires inventory above the UI page size. A visibility-only result leaves this row open. |

## Audit search history

| Evidence | Result | What unblocks the remaining observation |
| --- | --- | --- |
| Offline fixtures | Existing fixtures cover per-page metadata, opaque-token round trip, malformed envelopes, and same-page summary. New size-one cases preserve zero page number, total count, and total pages while following a token to either a distinct job or an empty terminal page. | Offline coverage is complete for the requested shapes. |
| Live module | PR #37 records verified account and tenant on the same session at `8bccd90`. The public cmdlet reached a distinct second job at page size one and the second response had no continuation. Both responses reported zero for those three counters. Track B performed no new replay. | To reproduce on this branch, use an approved verified session with access to Audit search history and at least two jobs visible to that principal at page size one. Observing a live empty terminal page requires a service response that actually returns that shape. |
| Native UI | Historical Audit shell and first-request capture exist. Native continuation remains unobserved. | An approved signed-in browser window with Audit search history read access and enough existing jobs visible to the principal to exceed the native history page size. Two jobs suffice for the module's size-one request but may fit on a single native page. |

## Native observation procedures

Devices follows PR #37 exactly. Use the same dedicated lab browser window throughout. Stop if it cannot be identified or asks for sign-in or consent. Compare the account and the organization explicitly shown as current with the approved values. A home organization or an organization merely offered by the switcher is insufficient. Once both match, open **Settings → Device onboarding → Devices** once. Record only account match, current organization match, device list visibility, and next-page control visibility. Stop there. Do not advance, inspect device details, or capture the response as part of this check.

For Audit, use a separate native observation in an approved browser window during a time agreed with Track A. Confirm the displayed account and current organization against the approved values. Open **Audit** and inspect the existing search history. Record whether the history and pagination control appear. If the control is available, advance once and record whether the native history view changes and whether the browser issued a continuation request for it. Record the response status, row count, whether any job is distinct, and whether more continuation is offered. Compare identifiers only in memory. Use existing jobs and leave search submission untouched.

For a separate device pagination observation and the audit observation, record verdicts and response metadata only. Keep tenant records, identifiers, browser state, and continuation values out of receipts. Track A confirmed it had no eligible browser window to hand off, and the Track B environment had no identifiable approved window. These procedures remain pending.

## Offline runs

| PowerShell | Resolved executable | Pester | Focused passed | Full passed | Failed / skipped |
| --- | --- | --- | ---: | ---: | --- |
| 7.6.6 | `/home/paseo/.local/share/powershell/7.6.6/pwsh` | 5.7.1 | 367 | 585 | 0 / 0 on each run |
| 7.7.0 | `/opt/microsoft/powershell/7/pwsh` | 5.7.1 | 367 | 585 | 0 / 0 on each run |

Run `tests/pester.ps1 -Focused -Output Normal` and `tests/pester.ps1 -Output Normal` with each executable and `-NoProfile -File`. The existing synthetic HTTP fixtures require localhost sockets. The sandbox initially denied those sockets. All four runs above completed with loopback available.

The optional `build/test-purview-read-qualification.ps1` smoke harness passed on 7.6.6. On 7.7.0, direct invocation fails at both base and Track B because `WebRequestSession` is unresolved before the first utility command loads its assembly. Preloading the Utility module passes the harness on Track B.

```sh
/usr/bin/pwsh -NoProfile -Command 'Import-Module Microsoft.PowerShell.Utility; & ./build/test-purview-read-qualification.ps1'
```

Integration handoff for the optional smoke harness is to load `Microsoft.PowerShell.Utility` before constructing its synthetic web sessions on 7.7. The shared Pester runner and roadmap require no changes for Track B.
