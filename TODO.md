# PurviewInternals TODO

This file tracks the remaining follow-up work that benefits from live tenant interaction or manual browser-assisted capture.

## Release posture

- [x] Good state for an initial push / PR.
- [x] Good state for a private preview release if the scope is framed around authenticated discovery, read-heavy coverage, and the write paths already backed by live evidence.
- [x] All 13 Endpoint DLP Settings write slices have been live-qualified on ShareMyLabs at `de96f10` (following merged PR `#92` `c75901b`) with apply, independent readback, restoration, and double-read full baseline verification. [Closed Issue #4][dlp-issue] · [December 26, 2026 qualification receipt][dlp-dec26]

## Manual or live-assisted follow-up

### Endpoint DLP Settings write qualification

- [x] Capture native create, edit, and delete for file extension, printer, and removable media groups. The repeatable Playwright flows and offline request fixtures are recorded in the [committed receipt][dlp-evidence].
- [x] **Lift the shared lab write freeze and qualify all 13 remaining Endpoint DLP write slices on `main` (`de96f10`).** Authorized by the owner on 2026-12-26 after PR `#92` (`c75901b`) integrated the superseded `#60`/`#61` work. Verified `Validated=True`, `AccountVerification=Verified`, and `ResourceTenantVerification=Verified` on ShareMyLabs, confirmed two matching baseline snapshots, qualified all 13 slices below with independent readback and restoration, and confirmed two consecutive post-restore full `PolicyConfig` snapshots matched the original baseline byte-for-byte. Spacing consecutive `Set-PolicyConfig` writes by ~5 seconds avoided transient HTTP 500 concurrency conflicts. [Issue #4][dlp-issue] · [December 26, 2026 qualification receipt][dlp-dec26]

| Slice | Demonstrated evidence | Status |
| --- | --- | --- |
| Windows path exclusions | Public `Set-PurviewEndpointDlpPathExclusion` / `Remove-PurviewEndpointDlpPathExclusion -Platform Windows` add, independent readback, removal, and double-read baseline restoration verified on `de96f10`. [Committed receipt][dlp-evidence] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Mac path exclusions | Public `Set-PurviewEndpointDlpPathExclusion` / `Remove-PurviewEndpointDlpPathExclusion -Platform Mac` literal add, independent readback, removal, and double-read baseline restoration verified on `de96f10`. [Merged PR #59][dlp-readback] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Windows and Mac default path toggles | Public `Set-PurviewEndpointDlpDefaultPathExclusionSetting` off/on toggles verified for both `-Platform Windows` and `-Platform Mac` with independent readback and double-read baseline restoration on `de96f10`. [Dec 26 receipt][dlp-dec26] | Qualified |
| Unallowed applications | Public `Set-PurviewEndpointDlpUnallowedApplication` / `Remove-PurviewEndpointDlpUnallowedApplication` disposable executable add, independent readback, removal, and double-read baseline restoration verified on `de96f10`. [Committed receipt][dlp-evidence] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Unallowed browsers | Public `Set-PurviewEndpointDlpUnallowedBrowser` / `Remove-PurviewEndpointDlpUnallowedBrowser` disposable add, independent readback, removal, and double-read baseline restoration verified on `de96f10`. [Committed receipt][dlp-evidence] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Advanced classification | Public `Set-PurviewEndpointDlpAdvancedClassificationSetting` bandwidth cap (`1000 → 1001 → 1000`), independent readback, and double-read baseline restoration verified on `de96f10`. [Committed receipt][dlp-evidence] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Always-on diagnostics | Public `Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting` storage cap (`1024 → 1025 → 1024`), independent readback, and double-read baseline restoration verified on `de96f10`. [Committed receipt][dlp-evidence] · [Dec 26 receipt][dlp-dec26] | Qualified |
| File quarantine | Public `Set-PurviewDlpFileQuarantineSetting` message-only update and reversal with fixed destination persisted, verified by independent readback, and restored full baseline on `de96f10`. [Issue #4 quarantine receipt][dlp-quarantine] · [Dec 26 receipt][dlp-dec26] | Qualified |
| Evidence collection | Public `Set-PurviewEndpointDlpEvidenceCollectionSetting` retention transition (`60 → 30 → 60`), independent readback, and double-read baseline restoration verified on `de96f10`. [Dec 26 receipt][dlp-dec26] | Qualified |
| Network share coverage | Public `Set-PurviewEndpointDlpNetworkShareCoverageSetting` toggle (`True → False → True`), independent readback, and double-read baseline restoration verified on `de96f10`. [Dec 26 receipt][dlp-dec26] | Qualified |
| Onboarded servers | Public `Set-PurviewEndpointDlpOnboardedServerSetting` toggle (`False → True → False`), independent readback, and double-read baseline restoration verified on `de96f10`. [Dec 26 receipt][dlp-dec26] | Qualified |
| Alert aggregation | Public `Set-PurviewDlpAlertAggregationSetting` toggle (`False → True → False`), independent readback, and double-read baseline restoration verified on `de96f10`. [Surface registry](build/metadata/purview-surface-registry.json#L2796) · [Dec 26 receipt][dlp-dec26] | Qualified |

[dlp-issue]: https://github.com/MSCloudInternals/PurviewInternals/issues/4
[dlp-evidence]: build/purview-browser-qualification.md#endpoint-dlp-write-evidence-by-family
[dlp-dec26]: build/purview-browser-qualification.md#december-26-2026-lab-qualification--all-13-endpoint-dlp-write-slices
[dlp-quarantine]: https://github.com/MSCloudInternals/PurviewInternals/issues/4#issuecomment-7248394611
[dlp-payload]: https://github.com/MSCloudInternals/PurviewInternals/pull/58
[dlp-readback]: https://github.com/MSCloudInternals/PurviewInternals/pull/59
[dlp-integrated]: https://github.com/MSCloudInternals/PurviewInternals/pull/92

### Other lab follow-up

- [x] Record the Communication Compliance portal reads, eDiscovery role mappings, and Insider Risk live shapes and counts. [ShareMyLabs receipt][sparse-lab]
- [x] Qualify disposable eDiscovery case create, readback, and removal. Two independent reads matched the empty baseline. [ShareMyLabs receipt][sparse-lab]
- [x] Record app retention policy and rule response shapes and verify the baseline after the disposable create attempt. [ShareMyLabs receipt][sparse-lab]
- [ ] Capture a populated Communication Compliance notice-template response when one is available. The lab returned an empty template list and the module exposes no reversible template write pair.
- [ ] Qualify per-case eDiscovery membership when a portal read surface is available. This revision does not export `Get-PurviewComplianceCaseMember`.
- [ ] Qualify the live eDiscovery MCP projection with portal-only operator verification. The current bridge operator guard returned `not_connected`. [ShareMyLabs receipt][sparse-lab]
- [ ] Qualify app retention policy create, readback, and removal. The disabled create and exact-name cleanup returned HTTP 500. Two independent policy and rule reads matched baseline. [ShareMyLabs receipt][sparse-lab]
- [x] Reconciled Endpoint DLP lab state against the verified baseline after lifting the write freeze; all disposable qualification artifacts were removed and confirmed absent across two consecutive full `PolicyConfig` reads (`de96f10`).

[sparse-lab]: build/purview-browser-qualification.md#december-26-2026-sharemylabs-sparse-workload-qualification

## Non-interactive follow-up

- [x] Stop automatic browser replay of admin writes after a transport failure. An unknown outcome requires checking the affected object or job before retrying.
- [x] Verify the initial native device page index and response container shape. Both `GET /apiproxy/mtp/ndr/dlpmachines` and `GET /apiproxy/edlp/dlpInternalApi/api/cloud/dlp/machines` from the first Devices view used `pageIndex=1`, `pageSize=50`, `lookingBackInDays=30`, and returned HTTP 200 with a top-level JSON array (9 records, no collection key or continuation header). [Native UI receipt](build/purview-browser-qualification.md#december-26-2026-native-purview-ui-wire-shape-qualification)
- [ ] Qualify the next native device page and terminal-page shape when a tenant has more than 50 onboarded devices. The observed UI had 9 devices and exposed no next-page control. The offline scanner accepts arrays and a conventional `value` envelope and bounds the scan by `-MaxPages`.
- [x] Qualify live module audit history continuation. On one verified lab session, `Get-PurviewAuditSearchResult -PageSize 1` returned a token; reusing it returned a different job and no further token. Use `HasMorePages` and `ContinuationToken`, not the reported page counters. [Lab receipt](build/purview-browser-qualification.md#november-25-2026-lab-results)
- [ ] Qualify native audit UI next-page request behavior when more than 150 jobs exist. The live Chromium UI check confirmed `GET /apiproxy/adtsch/AuditLogSearch?pageSize=150` top-level wire keys (`pageResult`, `continuationToken`, `pageNumber`, `totalPages`, `pageSize`, `currentPageResultCount`, `resultIndexOffset`, `totalCount`, `auditSearchRequestMetadata`) with 0 jobs and no next-page control. If a later native page becomes available, check whether the request sends the previous token unchanged in `x-ms-continuationtoken` (record token equality only, never the value). [Native UI receipt](build/purview-browser-qualification.md#december-26-2026-native-purview-ui-wire-shape-qualification)
- [x] Document supported Graph v1.0 audit-history semantics against the portal and module. [Transport comparison](docs/usage-reference.md#graph-v10-audit-history-transport)
- [x] Close the Graph v1.0 audit-history comparison follow-up. PurviewInternals intentionally uses portal-only authentication and does not require Graph API permissions. [Authentication scope](docs/usage-reference.md#graph-v10-audit-history-transport)
- [x] Select copied-profile capture tabs by portal origin so restored Edge helper tabs stay out of capture. [Merged PR #66](https://github.com/MSCloudInternals/PurviewInternals/pull/66)
- [x] Report actionable copied-profile launch diagnostics for explicit Playwright Chromium singleton failures. Verified with a disposable Chromium user data directory on Linux. [Capture runbook](docs/usage-reference.md#maintainer-discovery-workflow)
- [ ] Revisit module versioning / release notes when the Settings write scope is finalized.

## Sign-in follow-up

- [x] Document the Browser sign-in controls. `-BrowserPath` selects the browser and `-ProfilePath` selects the dedicated persistent profile. `-PrivateSession` takes precedence over `-ProfilePath` and starts with a temporary profile. `-WebSession` accepts an existing PowerShell web session. [Usage reference](docs/usage-reference.md#usage)
- [x] Qualify Windows Edge automatic cold sign-in and warm dedicated-profile reuse. Both runs verified the expected account and approved resource tenant before reading device health on the same connection. The underlying authentication method was unobserved. [Windows end-to-end read pair](build/purview-track-a-qualification.md#windows-end-to-end-read-pair)
- [x] Qualify warm dedicated Edge profile reuse on Parrot KDE Plasma/Wayland. The operator prepared the profile and a fresh PowerShell process connected in 6.32 seconds. [Status-only receipt](build/purview-browser-qualification.md#recorded-parrot-warm-profile-run)
- [ ] Qualify live `-PrivateSession` sign-in separately. Confirm the browser's private mode and check for `HasRetainedBrowserProfile: false` on a successful connection. [Temporary profile check](build/purview-browser-qualification.md#passkey-and-profile-reuse-qualification)
- [x] Discover supported Chromium executables on Linux and reuse a dedicated per-user profile through the existing Browser parameters. Validate defaults and reuse with synthetic browser and filesystem fixtures.
- [x] Make temporary-directory resolution portable in the existing Browser flow. On Linux, synthetic tests reproduced a failure when `TEMP` was unset because the flow builds a recovery profile path even with an explicit `-ProfilePath`. Cover both the recovery path and `-PrivateSession` with offline tests that leave `TEMP` unset.
- [x] Verify the signed-in account and effective resource tenant on the same authenticated Purview module session for the tested lab route. [Lab receipt](build/purview-browser-qualification.md#november-25-2026-lab-results)
- [ ] Qualify guest and multi-tenant routing, tenant switches, and workload overrides before expanding identity expectations beyond the tested route. See [Purview portal session identity](#purview-portal-session-identity).
- [x] Reject reconnect probes that would use the active `WebRequestSession` or its `CookieContainer`. Offline fixtures cover both aliases, independent replacement, reconnect after disconnect, and prepared local-only reconnect with `-SkipValidation`.
- [ ] Evaluate a supported Purview authorization flow for OS or browser SSO. Document the client registration, resource and redirect contract before adopting it. A successful documented MSAL sign-in establishes access to the authorized resource. A supported handoff from such a flow to the current Purview portal transport remains unverified. [MSAL overview](https://learn.microsoft.com/en-us/entra/identity-platform/msal-overview), [Authorization code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow)
- [ ] Qualify native passkey sign-in with ordinary browser or OS-mediated WebAuthn and a supported authenticator. Observe whether the dedicated browser window exposes the prompt. Test completion, cancellation, and same-session account and resource-tenant matches on supported browser and platform combinations in the approved lab. Record fixed phases and outcomes. [Qualification procedure](build/purview-browser-qualification.md#passkey-and-profile-reuse-qualification), [Entra passkey sign-in](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-sign-in-passkey), [Authenticator passkey sign-in](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-sign-in-passkey-authenticator)
- [x] Use one monotonic time budget across browser startup, DevTools polling, and recovery. Keep cleanup separately bounded. Offline fixtures cover empty polls, stalled local reads, explicit cancellation, and timeout during launch or cleanup.
- [x] Add `Disconnect-PurviewPortal` to clear connection state and token cache for the current PowerShell session. Discard results from connection operations that finish after a local disconnect.
- [x] Reject `-ResetProfile` before resolving or probing any profile path. The default and caller-selected paths lack persistent ownership records. Use a fresh temporary or dedicated persistent profile for a clean sign-in.
- [x] Verify pre-DevTools explicit cancellation and startup timeout with a disposable process. Both stop the tracked launcher and report the retained temporary profile.
- [ ] Observe early dedicated-window closure and host interruption in a visible terminal. [Early browser startup interruption](build/purview-browser-qualification.md#early-browser-startup-interruption)
- [ ] Check that Browser sign-in diagnostics stay within fixed phases and approved hostname categories during the remaining live sign-in scenarios. Record timing and outcomes without credential or tenant payloads.

| Module and inspected ref | Interactive browser and profile | Explicit SSO surface | Passkey surface |
| --- | --- | --- | --- |
| Purview | `Connect-PurviewPortal` Browser set and `Connect-PurviewPortalByBrowser` use a dedicated profile. Browser diagnostics report fixed stages and outcomes. | Dedicated Chromium profile can retain sign-in state. No separate broker integration. | Native browser or OS-mediated WebAuthn remains to be qualified. |
| M365Internals `21e8728` | `Connect-M365Portal -BrowserSignIn` uses browser profile controls. | `Connect-M365Portal -SSO` and the `BySSO` wrapper use Windows browser integration and DevTools session capture. | `-KeyFilePath` is available in the sibling software-passkey set. |
| XDRInternals `de6b04bb` | `Connect-XdrByBrowser` uses a dedicated profile. | `Connect-XdrBySSO` is Windows-first and can reuse existing Chromium profile state on Linux and macOS. It uses DevTools session capture. | `Connect-XdrBySoftwarePasskey -KeyFilePath` is available in the sibling. |

## Purview portal session identity

`Get-PurviewConnection -VerifyIdentity` corroborates the active portal session through its Compliance Manager principal and portal-issued Graph token. Graph `/me` corroborates the principal by object ID. Graph `/organization` corroborates the tenant ID used by the active portal route. Verification is scoped to that session and route and expires on refresh or replacement. Separate workload tenant overrides and guest or multi-tenant routing need qualification. [Lab results](build/purview-browser-qualification.md#november-25-2026-lab-results)

In Microsoft Entra B2B, the home tenant manages the external identity and the resource tenant hosts the resources being accessed. A guest can sign in with a home identity and have a distinct user object in the resource tenant. A guest UPN, email suffix, or `UserType` cannot establish the selected Purview organization. [Cross-tenant access](https://learn.microsoft.com/en-us/entra/external-id/cross-tenant-access-overview) · [B2B user properties](https://learn.microsoft.com/en-us/entra/external-id/user-properties)

| Source | What the evidence establishes |
| --- | --- |
| Module status and existing validation | `Get-PurviewConnection -Status` reports local connection and retained-profile state. The optional cached-role and bootstrap checks log success or status. The existing connection object can copy `-TenantId` from the selector and fill legacy fields using Graph-resource token metadata. Those fields and `Validated` leave portal identity unproven. Treat Graph access tokens as opaque. [Status cmdlet](PurviewInternals/functions/Get-PurviewConnection.ps1#L16) · [Connection setup](PurviewInternals/internal/functions/PortalTransport.ps1#L883) · [Access token guidance](https://learn.microsoft.com/en-us/entra/identity-platform/access-tokens) |
| Routing and service context | `-TenantId`, the portal URL tenant selector and proxy tenant headers express a requested route. Existing shared tenant context and role/entitlement results leave the authenticated principal and effective Purview tenant pair unproven. [Route dispatch](PurviewInternals/internal/functions/PortalTransport.ps1#L536) |
| Compliance Manager `ApplicationUserContext` | Its `userInfo.id` matched Graph `/me.id` in the lab. The live response lacked a populated UPN or tenant ID. [Route registry](build/metadata/purview-surface-registry.json#L4439) · [Captured-response example](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/compliance_manager.yml#L59) |
| Device workload `TenantContext` | The MTP `OrgId` GUID differed from the active Entra tenant ID. The check leaves this identifier scoped to MTP. [Response schema](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/common.yml#L1535) |
| Information Protection `TenantInfo` | The scanner settings response yielded no recognized tenant ID field in the lab. [Route schema](https://github.com/nathanmcnulty/nodoc/blob/19115790f65c41fabc2c06a3d05ec4cc4b06a902/specifications/nodoc-purview/specification/information_protection.yml#L2) |
| Purview account and organization UI | The operator can compare the displayed account and selected organization in the dedicated window when both are visible. Keep separate, run-specific account and organization observations using `Match`, `Mismatch`, or `Unknown`. A match applies to the displayed browser context. My Account lists home and affiliated organizations separately. Neither view establishes a machine-readable binding to the PowerShell web session. [Operator procedure](build/purview-browser-qualification.md) · [My Account organizations](https://support.microsoft.com/en-gb/accounts-billing/work-school/manage-organizations-for-a-work-or-school-account-in-the-my-account-portal) |
| Graph and Entra activity | Graph `/me` and `/organization` describe the authenticated Graph context. Entra sign-in details describe the identity and resource for a historical sign-in. Similar times or account labels cannot link a row to the current Purview web session, especially after warm reuse. [Graph user](https://learn.microsoft.com/en-us/graph/api/user-get?view=graph-rest-1.0) · [Graph organization](https://learn.microsoft.com/en-us/graph/api/organization-get?view=graph-rest-1.0) · [Entra sign-in details](https://learn.microsoft.com/en-us/entra/identity/monitoring-health/concept-sign-in-log-activity-details) |
| Other documented Purview transports | Security & Compliance PowerShell has its own connection metadata through `Get-ConnectionInformation`. The Purview governance data-plane APIs have their own authorization and account resources. Neither documentation describes a handoff that binds this module’s portal session to those contexts. [PowerShell connection information](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-connectioninformation?view=exchange-ps) · [Purview data-plane API authentication](https://learn.microsoft.com/en-us/purview/data-gov-api-rest-data-plane) |

Qualify guest and multi-tenant cases when lab data is available. Check how the portal-issued token's organization changes when switching the resource tenant, and check the namespace of the principal ID returned by Compliance Manager in each tenant. Keep browser UI observations separate from the module verdicts.
