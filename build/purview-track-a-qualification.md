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
