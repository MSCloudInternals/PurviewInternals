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
- [ ] Define the device inventory paging contract. `Get-PurviewDevice` applies filters to one returned page. The module registry uses `pageIndex=1`, while the reviewed nodoc spec calls the index zero-based and allows array or object responses. Verify the first-page and empty-page contracts before changing defaults. Cover empty pages so a null payload emits zero devices. Verify boolean and timestamp types against retained fixtures.
- [ ] Add audit search history continuation and verify output types. The module always sends an empty continuation header and reports tokens it cannot accept. Cover empty and populated pages and use the history job fields `createdTimeUtc` and `searchUser` when summarizing this schema.
- [ ] Tighten copied-profile capture ergonomics so future live runs are less sensitive to stale Edge helper tabs and profile lock artifacts.
- [ ] Revisit module versioning / release notes when the Settings write scope is finalized.
