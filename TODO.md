# PurviewInternals TODO

This file tracks the remaining follow-up work that benefits from live tenant interaction or manual browser-assisted capture.

## Release posture

- [x] Good state for an initial push / PR.
- [x] Good state for a private preview release if the scope is framed around authenticated discovery, read-heavy coverage, and the write paths already backed by live evidence.
- [ ] Not yet a broad stable release for all Settings-area writes. Endpoint DLP `Set-PolicyConfig` parity still needs stronger live evidence before those write paths should be presented as fully validated.

## Manual or live-assisted follow-up

- [x] Capture a successful UI **create / edit / delete** request for **Endpoint DLP file extension groups** and add a repeatable Playwright workflow that records the live `Set-PolicyConfig` request body.
- [x] Capture the same create / edit / delete flows for **printer groups** and **removable media groups** so all Endpoint DLP group families share the same repeatable evidence path.
- [ ] Capture at least one successful UI-backed write for the other high-value Settings slices that currently rely on `Set-PolicyConfig`, especially:
  - path exclusions
  - unallowed applications
  - unallowed browsers
  - advanced classification
  - always-on diagnostics
  - evidence collection
  - network share coverage
  - onboarded servers
  - alert aggregation
  - file quarantine
- [ ] Record any browser-visible correlation IDs, response bodies, or secondary follow-up requests associated with live `500` responses from `Set-PolicyConfig`.
- [ ] Seed and capture additional live tenant data where needed for the areas that still depend on sparse lab state, especially:
  - Communication Compliance policies and templates
  - eDiscovery cases / role mappings
  - Insider Risk policies and indicators
  - App retention policy evidence
- [ ] Re-run destructive cleanup for lab-created Endpoint DLP artifacts once the remaining write-parity gap is resolved.

## Non-interactive follow-up

- [x] Stop automatic browser replay of admin writes after a transport failure. An unknown outcome requires checking the affected object or job before retrying.
- [x] Verify the initial native device page index. Both the legacy and Endpoint DLP inventory requests from the first Devices view used `pageIndex=1`.
- [ ] Qualify the next native device page, response container and collection key, and terminal-page shape. The observed UI exposed no next-page control, and the browser tool exposed request URLs only. The offline scanner accepts arrays and a conventional `value` envelope and bounds the scan by `-MaxPages`.
- [ ] Qualify audit history continuation. The populated history view issued an initial `AuditLogSearch` request with `pageSize=150` and exposed no next-page control. Check the wire field names and whether a second native read carries the returned token unchanged in `x-ms-continuationtoken`. Record token equality only.
- [ ] Compare audit history semantics before replacing the portal transport with a supported API.
  - **Job history.** The Purview dashboard shows each job's creation time and creator. Both are absent from the documented Graph v1.0 `auditLogQuery` properties. `filterStartDateTime` and `filterEndDateTime` define the searched interval, and `userPrincipalNameFilters` selects audit subjects. Whether the Graph list includes portal-created jobs remains unknown. [Purview dashboard](https://learn.microsoft.com/en-us/purview/audit-search#search-job-dashboard), [Graph query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties), [Graph list API](https://learn.microsoft.com/en-us/graph/api/security-auditcoreroot-list-auditlogqueries?view=graph-rest-1.0)
  - **Keyword matching and completeness.** Portal keyword search matches indexed audit common-schema content. Graph `keywordFilter` matches non-indexed workload data. A Graph query can succeed with `isRecordCountLimitExceeded` set to `true`. [Purview search criteria](https://learn.microsoft.com/en-us/purview/audit-search#get-started-with-search), [Graph query properties](https://learn.microsoft.com/en-us/graph/api/resources/security-auditlogquery?view=graph-rest-1.0#properties)
- [ ] Tighten copied-profile capture ergonomics so future live runs are less sensitive to stale Edge helper tabs and profile lock artifacts.
- [ ] Revisit module versioning / release notes when the Settings write scope is finalized.

## Sign-in follow-up

- [ ] Qualify interactive sign-in with `Connect-PurviewPortal`. Document how `-BrowserPath` and `-ProfilePath` select a dedicated Chromium profile that may retain browser sign-in state, and how `-PrivateSession` starts with a temporary profile. Qualify native browser passkey prompts on supported platforms. The current `-WebSession` option accepts an already prepared PowerShell session.
- [x] Qualify warm dedicated Edge profile reuse on Parrot KDE Plasma/Wayland. The operator prepared the profile and a fresh PowerShell process connected in 6.32 seconds. [Status-only receipt](build/purview-browser-qualification.md#recorded-parrot-warm-profile-run)
- [ ] During the separate passkey qualification, observe the dedicated browser window and whether it exposes a sign-in prompt. Capture only fixed startup status for failures.
- [x] Discover supported Chromium executables on Linux and reuse a dedicated per-user profile through the existing Browser parameters. Validate defaults and reuse with synthetic browser and filesystem fixtures.
- [x] Make temporary-directory resolution portable in the existing Browser flow. On Linux, synthetic tests reproduced a failure when `TEMP` was unset because the flow builds a recovery profile path even with an explicit `-ProfilePath`. Cover both the recovery path and `-PrivateSession` with offline tests that leave `TEMP` unset.
- [ ] Identify documented or sanitized evidence of both the signed-in Purview identity and the selected resource tenant before adding public account and tenant expectations. Existing portal role/bootstrap responses and the shared MTP tenant context do not establish both. Use normal user-mediated sign-in and the account and organization controls to verify which fields follow the active organization, including a guest case when available. Record only field names and match or mismatch outcomes. Treat Graph access tokens as opaque. [Microsoft identity platform access tokens](https://learn.microsoft.com/en-us/entra/identity-platform/access-tokens)
  - Qualify the existing Compliance Manager `ApplicationUserContext` response separately if it exposes the necessary fields. The module's overview fixture shows a user ID and tenant license. The proxy can send a caller-supplied tenant selector. Evidence must establish that the account and resource tenant belong to the authenticated module session and that the tenant field is authoritative for that context. Check member and guest behavior and how an unavailable or conflicting response is reported before using it for verification.
- [x] Reject reconnect probes that would use the active `WebRequestSession` or its `CookieContainer`. Offline fixtures cover both aliases, independent replacement, reconnect after disconnect, and prepared local-only reconnect with `-SkipValidation`.
- [ ] Evaluate a supported Purview authorization flow for OS or browser SSO. Document the client registration, resource and redirect contract before adopting it. A successful documented MSAL sign-in establishes access to the authorized resource. A supported handoff from such a flow to the current Purview portal transport remains unverified. [MSAL overview](https://learn.microsoft.com/en-us/entra/identity-platform/msal-overview), [Authorization code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow)
- [ ] Qualify passkey parity with ordinary browser or OS-mediated WebAuthn and a supported authenticator. The user selects and approves the authenticator in the normal sign-in UI. Test supported browser and platform combinations, cancellation, and identity matches in the approved lab. Record fixed phases and outcomes. [Entra passkey sign-in](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-sign-in-passkey), [Authenticator passkey sign-in](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-sign-in-passkey-authenticator)
- [x] Use one monotonic time budget across browser startup, DevTools polling, and recovery. Keep cleanup separately bounded. Offline fixtures cover empty polls, stalled local reads, explicit cancellation, and timeout during launch or cleanup.
- [x] Add `Disconnect-PurviewPortal` to clear connection state and token cache for the current PowerShell session. Discard results from connection operations that finish after a local disconnect.
- [x] Reject `-ResetProfile` before resolving or probing any profile path. The default and caller-selected paths lack persistent ownership records. Use a fresh temporary or dedicated persistent profile for a clean sign-in.
- [ ] Qualify cancellation before DevTools startup when browser closure cannot yet be observed.
- [ ] Qualify the browser path with module diagnostics limited to fixed phases and approved hostname categories. Verify the expected account and tenant before read-only device inventory and audit history checks. Record timing and outcomes without credential or tenant payloads.

| Module and inspected ref | Interactive browser and profile | Explicit SSO surface | Passkey surface |
| --- | --- | --- | --- |
| Purview | `Connect-PurviewPortal` Browser set and `Connect-PurviewPortalByBrowser` use a dedicated profile. Browser diagnostics report fixed stages and outcomes. | Dedicated Chromium profile can retain sign-in state. No separate broker integration. | Native browser or OS-mediated WebAuthn remains to be qualified. |
| M365Internals `21e8728` | `Connect-M365Portal -BrowserSignIn` uses browser profile controls. | `Connect-M365Portal -SSO` and the `BySSO` wrapper use Windows browser integration and DevTools session capture. | `-KeyFilePath` is available in the sibling software-passkey set. |
| XDRInternals `de6b04bb` | `Connect-XdrByBrowser` uses a dedicated profile. | `Connect-XdrBySSO` is Windows-first and can reuse existing Chromium profile state on Linux and macOS. It uses DevTools session capture. | `Connect-XdrBySoftwarePasskey -KeyFilePath` is available in the sibling. |
