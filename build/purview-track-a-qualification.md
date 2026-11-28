# Track A connection qualification

Recorded on `paseo-lxc` on 2026-11-28. Track base `507e8baef0a16894a92cd8aa8ca51c397b80ccca`. Probe and offline test revision `6511ebf0476b1311e2ffcba17dd71f1dd2d3687d`.

| Observation | Cold connection probe | Warm profile reuse |
| --- | --- | --- |
| PowerShell | 7.7.0, `/usr/bin/pwsh -NoProfile -NonInteractive` | Pending |
| Browser | No trusted Chromium launcher found | Pending |
| Sign-in method used | None. Browser discovery stopped the attempt | None |
| Profile | Fresh dedicated path supplied. Directory creation never started | Pending. No profile from the cold probe |
| Connection elapsed time | 75 ms, measured around `Connect-PurviewPortal` | Pending |
| Expected principal verdict | Unknown. No connected session for verification | Unknown |
| Expected resource tenant verdict | Unknown. No connected session for verification | Unknown |
| Same-connection read | Pending after connection and identity verification | Pending |

The initial fresh-process invocation failed during public parameter binding with `TypeNotFound` for `Microsoft.PowerShell.Commands.WebRequestSession`. The fix loads the built-in Utility module when the type is absent. The offline fixture in `Connect-PurviewBrowserProfileLifetime.Tests.ps1` starts a fresh PowerShell process and supplies a missing browser path. It expects the browser-discovery error and an untouched profile path.

After the fix, the ordinary Browser parameter set with default validation reached Linux browser discovery. The session exposed neither a supported local launcher nor a graphical display. A user-local Chromium package download in the restricted execution environment failed at DNS resolution. Cold native WebAuthn requires a trusted browser, a visible browser session and an approved enrolled authenticator on the host. Host-local passkey files were present. The software-assisted entry point exercised by the historical MCP receipt is for M365. This revision of Purview has no software-passkey parameter set, and the files were left untouched. Prompt-free warm reuse on this host remains pending a successful cold run. No shared account or profile was used. Track B confirmed it was working offline and was told no eligible browser window was available.

Historical evidence covers same-session identity and the module audit read, plus warm Edge reuse on a previously prepared profile. [PR #37](https://github.com/MSCloudInternals/PurviewInternals/pull/37), [Purview browser qualification](purview-browser-qualification.md), [M365 lab qualification](https://github.com/MSCloudInternals/M365Internals/blob/727b50ad6c3e5af1e8d27f6800e73f0158cac8f7/mcp/README.md#lab-qualification)

## Offline verification

Both suites use the pinned Pester 5.7.1 runner from the Track A base. Run `<executable> -NoProfile -NonInteractive -File ./tests/pester.ps1 -Output Normal` for the full suite and add `-Focused` for the focused suite. The full suite includes the service-authentication fixtures for blank tokens and redacted HTTP failures.

| Executable invoked | PowerShell | Suite | Passed | Failed | Skipped |
| --- | --- | --- | ---: | ---: | ---: |
| `/home/paseo/.local/bin/pwsh` | 7.6.6 | Focused | 363 | 0 | 0 |
| `/home/paseo/.local/bin/pwsh` | 7.6.6 | Full | 586 | 0 | 0 |
| `/usr/bin/pwsh` | 7.7.0 | Focused | 363 | 0 | 0 |
| `/usr/bin/pwsh` | 7.7.0 | Full | 586 | 0 | 0 |

## Windows follow-up

Recorded on `paseo-windows` on 2026-11-28. The worker verified the bundle checksum and checked out `f9f5bdbe16cd49d0c2559b211dd63c743c97193b`. Its production code matches `6511ebf0476b1311e2ffcba17dd71f1dd2d3687d`. All runs used PowerShell 7.7.0 and Edge 158.0.4370.45 in the host owner's Windows desktop session.

The initial pair connected through the ordinary `Connect-PurviewPortal` Browser entry point in 10,365 ms on a fresh dedicated profile and 8,610 ms using the retained profile in a fresh PowerShell process. Both connections completed without an operator gesture and retained the profile. The warm run confirmed a visible dedicated Edge window. The observed method was automatic browser sign-in. Native WebAuthn, software-assisted sign-in, and the underlying SSO mechanism remain unverified.

| Identity-only observation | Cold with a second fresh dedicated profile | Warm from the initial retained profile |
| --- | --- | --- |
| Preflight | 2,559 ms | 2,227 ms |
| Resolve expected identity | 3,510 ms | 3,347 ms |
| Import | 51,070 ms | 85,176 ms |
| Connect | 9,763 ms | 29,692 ms |
| Module identity verification | 3,478 ms | 2,886 ms |
| Independent comparison | 473 ms | 1,504 ms |
| Sign-in | Automatic; profile retained | Automatic; profile retained |
| Account verification | Verified; named principal matched | Verified; named principal matched |
| Resource tenant verification | Verified; home tenant matched | Verified; home tenant matched |
| Same-connection workload read | Pending resource confirmation | Pending resource confirmation |

The Windows desktop account independently supplied the expected principal. The worker checked the local UPN privately and compared its Entra SID-derived object ID with the active portal principal. Domain-specific Microsoft Entra discovery independently resolved the account's home tenant. Both portal routes and the Windows join tenant matched it. The automatic execution reviewer declined a supplemental Graph call. The completed comparison used host-local Windows identity and the existing portal session.

The automatic execution reviewer also blocked `Get-PurviewDeviceHealth` pending direct operator confirmation that the account's home tenant is the approved Purview resource. No workload read ran and no workload authorization response was observed. After confirmation, the end-to-end pair still needs to verify both identities and perform the read on each exact connection. The Windows results leave the Linux browser-discovery milestone open.

### Windows end-to-end read pair

The operator confirmed the account's home tenant as the approved Purview resource. On the same pinned Windows revision, PowerShell 7.7.0 ran the ordinary Browser entry point with visible Edge 158.0.4370.45. The cold run used a new owner-private profile. The warm run reused that exact profile in a fresh PowerShell process.

| Phase | Cold | Warm |
| --- | ---: | ---: |
| Preflight | 1,911 ms | 2,301 ms |
| Resolve expected identity | 1,628 ms | 1,293 ms |
| Module import | 51,120 ms | 52,292 ms |
| Browser connection | 11,895 ms | 9,494 ms |
| Module identity verification | 2,329 ms | 2,588 ms |
| Independent identity comparison | 716 ms | 957 ms |
| Device-health read and post-read checks | 13,071 ms | 3,149 ms |

Both runs connected automatically without an operator gesture. The warm run reused the retained profile. The underlying cold authentication mechanism remains unknown. Native WebAuthn and software-assisted Purview sign-in remain unverified.

Each run called `Get-PurviewConnection -VerifyIdentity` before the read. The account and tenant verdicts were both `Verified`, and independent comparisons matched the expected principal and approved resource tenant. Each run then called `Get-PurviewDeviceHealth` once. Both calls returned populated `Int64` counts for all five windows. After each read, the active connection, web session, and connection revision were unchanged and both identity verdicts remained `Verified`. Both reads succeeded without an HTTP authorization denial.

This qualifies Windows automatic cold sign-in and warm reuse with same-session identity and device-health reads. Linux cold sign-in remains blocked at browser discovery.
