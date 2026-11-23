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
- [x] Make temporary-directory resolution portable in the existing Browser flow. On Linux, synthetic tests reproduced a failure when `TEMP` was unset because the flow builds a recovery profile path even with an explicit `-ProfilePath`. Cover both the recovery path and `-PrivateSession` with offline tests that leave `TEMP` unset.
- [ ] Add explicit software-passkey and cached-account SSO options to the existing `Connect-PurviewPortal` command. The current command accepts neither a software passkey object nor a JSON path and has no explicit SSO mode. Use the sibling file-based contract where it fits and decide separately whether in-memory passkey input is needed. Reuse the sibling authentication helpers where platform, account-selection and session semantics match, then establish the session through Purview's existing connection path.
- [ ] Keep module-managed authentication material in memory for the active connection. Use caller-provided passkey material only for the requested sign-in and avoid copying, persisting or logging it. Reuse browser account state only from an explicitly selected, dedicated profile and preserve that profile. Handle cancellation, consent requirements, expired sessions and unavailable platforms with actionable outcomes. Clean up owned temporary browsers and profiles, and require evidence of the exact signed-in account and tenant before reporting a usable connection.
- [ ] Cover parameter dispatch, malformed or missing input, expired session state, account or tenant mismatch, cancellation, cleanup and redacted diagnostics with offline fixtures. Qualify each supported flow in the approved lab, including native browser WebAuthn and any new file-backed or cached-account mode. Verify the expected account and tenant before read-only device inventory and audit history checks. Record flow and validation outcomes without credential or tenant payloads.
