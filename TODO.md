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
- [ ] Establish the signed-in account and selected resource tenant on the same authenticated module session before adding public expectations. See [Purview portal session identity](#purview-portal-session-identity).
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

## Purview portal session identity

The reviewed documentation and existing module evidence do not establish a supported source for both the authenticated principal and the effective Purview resource tenant on the active portal web session. Keep `AccountVerification` and `ResourceTenantVerification` at `Unknown` until that source is qualified.

In Microsoft Entra B2B, the home tenant manages the external identity and the resource tenant hosts the resources being accessed. A guest can sign in with a home identity and have a distinct user object in the resource tenant. A guest UPN, email suffix, or `UserType` cannot establish the selected Purview organization. [Cross-tenant access](https://learn.microsoft.com/en-us/entra/external-id/cross-tenant-access-overview) · [B2B user properties](https://learn.microsoft.com/en-us/entra/external-id/user-properties)

| Source | What the evidence establishes |
| --- | --- |
| Module status and existing validation | `Get-PurviewConnection -Status` reports local connection and retained-profile state. The optional cached-role and bootstrap checks log success or status. The existing connection object can copy `-TenantId` from the selector and fill legacy fields using Graph-resource token metadata. Those fields and `Validated` leave portal identity unproven. Treat Graph access tokens as opaque. [Status cmdlet](PurviewInternals/functions/Get-PurviewConnection.ps1#L16) · [Connection setup](PurviewInternals/functions/Set-PurviewConnectionSettings.ps1#L175) · [Access token guidance](https://learn.microsoft.com/en-us/entra/identity-platform/access-tokens) |
| Routing and service context | `-TenantId`, the portal URL tenant selector and proxy tenant headers express a requested route. Existing shared tenant context and role/entitlement results leave the authenticated principal and effective Purview tenant pair unproven. [Route dispatch](PurviewInternals/internal/functions/Invoke-PurviewRegisteredRoute.ps1#L22) |
| Compliance Manager `ApplicationUserContext` | A tracked read through the portal proxy. The captured-response example lists `userInfo.id` and `userInfo.userPrincipalName`. Its tenant section has no tenant ID. The lab still needs to establish the account ID's namespace and whether this context describes the effective principal for the requested reads. [Route registry](build/metadata/purview-surface-registry.json#L4439) · [Captured-response example](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/compliance_manager.yml#L59) |
| Device workload `TenantContext` | The observed shared MTP response has an `OrgId` GUID and no principal field. Compare it with the independently known resource tenant in the lab. Its identifier namespace and scope across audit and eDiscovery remain unverified. [Response schema](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/common.yml#L1535) |
| Information Protection `TenantInfo` | A proxy GET observed for the Information Protection scanner settings experience. The schema leaves the response shape open. The lab still needs to establish whether the response contains an effective resource-tenant identifier and whether it applies to other Purview workloads. [Route schema](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/information_protection.yml#L2) |
| Purview account and organization UI | The operator can compare the displayed account and selected organization in the dedicated window when both are visible. Keep separate, run-specific account and organization observations using `Match`, `Mismatch`, or `Unknown`. A match applies to the displayed browser context. My Account lists home and affiliated organizations separately. Neither view establishes a machine-readable binding to the PowerShell web session. [Operator procedure](build/purview-browser-qualification.md) · [My Account organizations](https://support.microsoft.com/en-gb/accounts-billing/work-school/manage-organizations-for-a-work-or-school-account-in-the-my-account-portal) |
| Graph and Entra activity | Graph `/me` and `/organization` describe the authenticated Graph context. Entra sign-in details describe the identity and resource for a historical sign-in. Similar times or account labels cannot link a row to the current Purview web session, especially after warm reuse. [Graph user](https://learn.microsoft.com/en-us/graph/api/user-get?view=graph-rest-1.0) · [Graph organization](https://learn.microsoft.com/en-us/graph/api/organization-get?view=graph-rest-1.0) · [Entra sign-in details](https://learn.microsoft.com/en-us/entra/identity/monitoring-health/concept-sign-in-log-activity-details) |
| Other documented Purview transports | Security & Compliance PowerShell has its own connection metadata through `Get-ConnectionInformation`. The Purview governance data-plane APIs have their own authorization and account resources. Neither documentation describes a handoff that binds this module’s portal session to those contexts. [PowerShell connection information](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-connectioninformation?view=exchange-ps) · [Purview data-plane API authentication](https://learn.microsoft.com/en-us/purview/data-gov-api-rest-data-plane) |

Look for a Microsoft-documented read-only current-context contract for the existing Purview portal session. In an approved lab, start with the Compliance Manager and device workload proxy GETs above, using the same web session and connection revision with automatic refresh suppressed. Record field names and match verdicts only. Establish the identifiers for the authenticated account and the effective resource tenant, including the account identifier’s namespace. A resource-tenant user ID, a home identity, and an optional display name have different roles. Validate that the tenant result follows the selected resource organization and cannot merely echo a requested route. Keep module verification at `Unknown` while route scope or identifier semantics remain unresolved.

Start with inert fixtures once a source is established. Cover a matching member, a guest whose home and resource tenants differ, independent account and tenant mismatches, missing or conflicting fields, and a result that arrives after disconnect or reconnect. Compare the returned identity to approved expectations while the exact session and connection revision remain active. Qualify only the route and tenant scope covered by that source. Keep operator observations out of the module verification fields. Record field names, timing and verdicts in any separately approved lab check. Keep device inventory and audit history gated until both identity checks have same-session evidence.
