# Parrot browser sign-in qualification

Use this procedure after any other portal work has finished and both the lab account and resource tenant have been agreed privately. On Parrot, open Konsole from the visible KDE Plasma desktop. Change to the reviewed worktree, then run `pwsh -NoLogo -NoProfile` with transcription and tracing off. Run the block once in that PowerShell session.

Use the Plasma task switcher to check that a new dedicated browser window actually appeared. The regular browser may still be open with a different account. Parrot uses Wayland, and an X11 window list can omit native Wayland windows. Direct observation is the visibility check. If you cannot see the new window, stop the attempt with Ctrl+C and report whether a window appeared. Avoid rerunning from a remote shell to test visibility.

```powershell
$DebugPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$phase = 'Import'
$status = $null
$startup = $null
$cleanupWarnings = @()
try {
    Import-Module ./PurviewInternals/PurviewInternals.psd1 -ErrorAction Stop
    $phase = 'BrowserSignIn'
    $null = Connect-PurviewPortal -SkipValidation -ErrorAction Stop -WarningVariable cleanupWarnings 6>$null
    $status = Get-PurviewConnection -Status -ErrorAction Stop
    $outcome = if ($status.Connected) { 'Connected' } else { 'Disconnected' }
}
catch {
    $errorId = ($_.FullyQualifiedErrorId -split ',', 2)[0]
    $diagnostic = $_.TargetObject
    $outcome = switch ($errorId) {
        'PurviewBrowserSignInCancelled' { 'Cancelled' }
        'PurviewBrowserEndpointUnavailable' { 'EndpointUnavailable' }
        'PurviewBrowserSignInTimedOut' { 'TimedOut' }
        'PurviewBrowserDefaultProfileUnsafe' { 'ProfileUnavailable' }
        default { 'Failed' }
    }
    if ($errorId -in @('PurviewBrowserSignInCancelled', 'PurviewBrowserEndpointUnavailable',
            'PurviewBrowserSignInTimedOut', 'PurviewBrowserSignInFailed') -and
        $diagnostic -is [pscustomobject] -and
        $diagnostic.Attempt -is [int] -and $diagnostic.Attempt -in @(1, 2) -and
        $diagnostic.Stage -is [string] -and $diagnostic.Stage -cin @('AttemptStart',
            'ProfilePreparation', 'BrowserLaunch', 'DevToolsStartup', 'InteractiveSignIn') -and
        $diagnostic.ElapsedMilliseconds -is [long] -and $diagnostic.ElapsedMilliseconds -ge 0) {
        $startup = [pscustomobject]@{
            Attempt = $diagnostic.Attempt
            Stage = $diagnostic.Stage
            ElapsedMilliseconds = $diagnostic.ElapsedMilliseconds
        }
    }
}
$warningMessages = @($cleanupWarnings | ForEach-Object { $_.Message })
$cleanup = 'NoneReported'
$cleanupAction = $null
if ($warningMessages -cmatch '^PurviewTemporaryProfileRetained:') {
    $cleanup = 'TemporaryProfileRetained'
    $cleanupAction = 'Close any dedicated window for this attempt before reconnecting. See the temporary-profile cleanup guidance.'
}
elseif ($warningMessages -cmatch '^PurviewTemporaryProfileCleanupIncomplete:') {
    $cleanup = 'TemporaryProfileCleanupIncomplete'
    $cleanupAction = 'See the temporary-profile cleanup guidance to identify the directory for this attempt.'
}
[pscustomobject]@{
    Phase = $phase
    Outcome = $outcome
    Startup = $startup
    Status = $status
    Cleanup = $cleanup
    CleanupAction = $cleanupAction
} | ConvertTo-Json -Depth 3
```

In the visible browser, complete the normal sign-in prompts for the approved account. If the Purview account menu and selected organization are both visible in that window, compare each with the approved values. Cancel on a mismatch or unexpected consent. If the browser closes before either check is possible, record that check as unknown. Share only the JSON report and a match, mismatch, or unknown outcome for each visible check.

On a handled failure, `Startup` reports the last stage entered, the attempt number, and elapsed milliseconds since the first attempt. `AttemptStart` means setup for that attempt had yet to begin. `ProfilePreparation` covers profile, port, and argument setup. `BrowserLaunch` covers starting the launcher. `DevToolsStartup` covers waiting for the local browser endpoint. `InteractiveSignIn` means the startup check returned and sign-in polling began. None of these stages confirms a visible window. The report can have an empty `Startup` for earlier discovery failures or when run with an older module.

`EndpointUnavailable` means the browser endpoint accepted a startup check and later refused a connection. It leaves the cause of the window loss unknown. Review the outcome with the operator before retrying.

`-SkipValidation` leaves optional session validation out of this first sign-in check. Ordinary session setup can still occur. `Connected` describes local module state. `HasRetainedBrowserProfile` reports whether the module offers a browser profile for reuse by the active connection. A false value does not establish that a profile was deleted. Account and resource-tenant verification both remain `Unknown` in module output. A browser observation alone leaves the module's session binding unproven. Keep this run to sign-in and status. Device and audit reads wait for independent account and resource-tenant evidence tied to the module session.

For a separate two-run profile reuse check, use the same dedicated profile from two fresh PowerShell sessions on the same desktop. Complete the first run and wait for it to finish before starting the second. Use the same approved account and resource tenant for both runs. The dedicated profile can use an approved account different from the everyday browser's account. Record only whether the second run reused browser sign-in or prompted again, the status JSON, and the match, mismatch, or unknown UI checks. Run the default Browser mode both times. PrivateSession gets a separate temporary profile and is outside this reuse check. A prompt-free second run demonstrates dedicated-profile reuse, while module identity verification still requires its own evidence.

### Recorded Parrot warm-profile run

On 2026-11-23 at 21:54:41 UTC, a fresh PowerShell process on Parrot KDE Plasma/Wayland connected using the same dedicated Edge profile that the operator confirmed preparing by signing in. It ran the status-only Browser handoff with an explicit dedicated profile and `-SkipValidation` from source `c7d38bf2966b4ac5530164dc5de2580a593760ca`. The desktop service took 6.32 seconds from start to writing status.

| Status | Observed value |
| --- | --- |
| `Outcome` | `Connected` |
| `Connected` | `true` |
| `HasRetainedBrowserProfile` | `true` |
| `AccountVerification` | `Unknown` |
| `ResourceTenantVerification` | `Unknown` |

No operator action was requested for the warm run. The tooling could not see the dedicated Edge prompt. The record qualifies profile reuse on Parrot. Any separately observed account or organization belongs in the operator observations, and device and audit reads still require module-session identity evidence.

## Native Devices UI follow-up (not run)

For the pending browser-only check, use the same dedicated lab browser window throughout. Stop if it cannot be identified or asks for sign-in or consent. Compare the account and the organization explicitly shown as current against the approved values; a home organization or an organization offered in a switcher does not count. Only after both match, open **Settings → Device onboarding → Devices** once and note whether the list and a next-page control are visible. Do not advance or inspect device details. Record only match and visibility verdicts, not identifiers. This does not verify the module session or qualify a second device page.

## Temporary-profile cleanup

The module removes temporary profiles automatically only when setup ends before launch is attempted. A launcher can exit and its local endpoint can refuse connections while a child process still uses the profile. After a launch attempt, the module leaves the profile on disk. A temporary profile left on disk can contain sensitive local browser state. The module never offers it for browser-profile reuse.

The JSON reports `TemporaryProfileRetained` when launch was attempted with a temporary profile, and `TemporaryProfileCleanupIncomplete` when prelaunch removal failed. `NoneReported` means the command emitted neither cleanup notice. Close any dedicated window for that attempt before reconnecting. If you can identify the exact module-created directory for that attempt in the system temporary folder, remove only that directory after you verify the browser is no longer using it. Its name starts with `PurviewInternals-Browser-`. Leave unidentified directories in place.

## Early browser startup interruption

An offline fixture uses a disposable Linux process with synthetic DevTools reads. Explicit cancellation reports `PurviewBrowserSignInCancelled`. If startup reaches its 20-second limit with no recovery attempt available, it reports `PurviewBrowserSignInTimedOut` even when the overall budget has time left. Both report the `DevToolsStartup` stage, stop the tracked launcher, and warn that the temporary profile was retained.

For the remaining operator check, run the status-only procedure above in a visible terminal with `-PrivateSession -TimeoutSeconds 30` added to the connection call. Close the dedicated window as soon as it appears. Leave sign-in and consent prompts untouched. Record the sanitized outcome, stage, cleanup notice, and whether the window appeared and closed. A timeout at `DevToolsStartup` indicates startup ended without reaching the endpoint. `EndpointUnavailable` indicates that the endpoint was reached before closure was detected.

On a separate invocation with the same switches, add `-WarningAction Continue` to the connection call and press Ctrl+C during startup. Record whether the prompt returned, whether a dedicated window remained, and any cleanup notice printed by the host. The host can stop the pipeline before it prints the JSON report. If the stage is unavailable, record it as unknown. Follow the temporary-profile cleanup guidance after each attempt.

## Passkey and profile-reuse qualification

Start with a supported Edge or Chrome build, an approved lab account and tenant, and an already enrolled authenticator permitted by Entra policy. Use the normal sign-in page and let the operator select and approve the browser or OS prompt. The Entra matrix describes browser and authenticator support, which each Purview handoff still needs to qualify. [Entra passkey compatibility](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-fido2-compatibility), [Synced passkey sign-in](https://learn.microsoft.com/en-us/entra/identity/authentication/how-to-sign-in-passkey)

| Platform | Planned operator check |
| --- | --- |
| Parrot Linux | Start with the visible Konsole procedure above and a supported system-installed Edge or Chrome. Check the approved authenticator in the dedicated window, then qualify reuse in a second session. |
| Windows | Start in a visible local PowerShell terminal with Edge or Chrome and the dedicated profile. Check the same-account reuse and an Entra-approved browser or OS authenticator. |
| macOS | Use the full trusted Edge or Chrome executable path with `-BrowserPath` and a dedicated owner-private directory with `-ProfilePath`. Qualify these explicit paths and the approved authenticator before considering automatic discovery or profile defaults. |

Run the warm profile check with the same approved account and selected tenant. For the separate temporary check, add `-PrivateSession` to the connection call. Confirm the browser's private window indicator and, if the connection succeeds, `HasRetainedBrowserProfile: false` in the status output. Chrome, Chromium, and Brave use the Incognito argument for recognized launchers, and Edge uses InPrivate. An unfamiliar wrapper receives the existing InPrivate argument, so confirm the mode visually. Browser and organization policy can affect which sign-in choices appear. Record whether the dedicated window and the approved passkey option appeared, whether the operator completed or cancelled the prompt, and whether a second persistent run prompted again. If a passkey prompt is cancelled and the browser remains open, close the dedicated window or stop the PowerShell invocation. Share only the outcome labels, the status JSON, and match, mismatch, or unknown UI observations. [Chromium Incognito argument](https://chromium.googlesource.com/chromium/src/+/5a60c8bb002e4573dd0809f4a78d56b4c9720add/chrome/common/chrome_switches.cc), [Microsoft Edge InPrivate policy](https://learn.microsoft.com/en-us/DeployEdge/microsoft-edge-policies/inprivatemodeavailability)

Warm reuse qualifies the dedicated browser profile. A broker option requires a documented client registration, authorized Purview resource, and supported handoff to the module's transport. WAM is a Windows broker for an application using MSAL. Module account and resource-tenant verification require separate evidence tied to the exact module session. A supplied `-TenantId` serves as a routing selector. [MSAL system browser guidance](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/using-web-browsers), [MSAL with WAM](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/desktop-mobile/wam)

For the offline read fixture, run `pwsh -NoProfile -NonInteractive -File ./build/test-purview-read-qualification.ps1` in a separate process. The fixture uses synthetic identities and stubbed reads. Its output describes device paging and audit history shape without certifying live account or tenant identity.

## Release candidate checks starting from PR #35

Run the dedicated-profile check across two fresh PowerShell processes and record whether the second run prompted. In the PowerShell process used for workload reads, connect with normal validation and run `Get-PurviewConnection -VerifyIdentity`. Record both verdicts. This check establishes the account and tenant evidence for the active portal route. [Session identity criteria](../TODO.md#purview-portal-session-identity)

After a successful verified connection, attempt one reconnect that fails during validation. Compare the active connection, session and retained-profile state before and after the failure. In the same PowerShell process, repeat one approved read to establish that the preserved session is still usable. The offline reconnect fixture covers session and retained-profile visibility during a candidate probe, successful replacement, transport failure and a sign-in page returned with HTTP 200. The fixture establishes local behavior under those inputs.

Use only existing lab data in the verified session. Check that the active connection and its web session are still the same before and after each read. If automatic refresh or a reconnect replaces them, re-establish identity on the replacement before proceeding. Record sanitized shape metadata and outcomes for these checks.

| Read | Evidence to record | Evidence available at PR #35 |
| --- | --- | --- |
| `Get-PurviewDeviceHealth` | Check all five count windows. Record the response field name, count value type and whether each count is zero or populated. | The portal report routes were previously observed. The current cmdlet's live count shapes remain unverified. |
| `Get-PurviewAuditSearchResult` and `Get-PurviewAuditSearchSummary` | Capture the first page in memory and summarize that same object. For a small lab, use `Get-PurviewAuditSearchResult -PageSize 1`. If it has a continuation, request exactly one more page with the same page size and the opaque token from the first page. Record page indices, row counts, field names and whether continuation occurred. An empty first page or a first page without a token leaves continuation unobserved. | Prior browser capture of an empty page. The candidate distinguishes a malformed response from an explicit empty page. Populated pages and continuation have synthetic coverage. |
| `Get-PurviewEDiscoveryCase` | Record whether case listing is empty or populated and which case fields are present. With an existing case, compare a local filter using a returned ID against that case. | Earlier portal capture of an empty list. A populated live case and its filter result remain unverified. |

Keep account identifiers, tenant identifiers, record contents and continuation values out of the shared receipt. Record the browser, OS, sign-in mode and exact source revision for each observed run.

### November 25, 2026 lab results

The dedicated Parrot Edge profile was reused from two fresh PowerShell processes at `5738f4a833a09821a69f20b4348e922b9df3b08a`. Both connected and retained the same dedicated profile without operator input. The two runs took 6.53 and 6.68 seconds, with status-only setup.

On `f1d4ef4b70e87342748aabd8c8a66a11b742ef08`, normal browser setup and `Get-PurviewConnection -VerifyIdentity` returned `Verified` for both fields. Graph `/me` corroborated the Compliance Manager principal, and Graph `/organization` corroborated the active portal tenant route. Both Graph reads used a token issued by the same portal web session. The separate MTP `OrgId` differed from the route's Entra tenant ID, and the Information Protection response supplied no recognized tenant ID. The identity check uses neither field.

An independent prepared reconnect candidate lacked the required portal cookie and was rejected during setup. The original session, connection revision, retained profile and verification status persisted. The module then read the following results on that same connection.

| Read | Observed result | Coverage still open |
| --- | --- | --- |
| Device health | All five windows returned populated `Count` values of type `Int64`. | Other accepted count types and zero-count windows have no live result from this run. |
| Audit history | Page 0 returned an array with one row. The summary used that exact page object. A separate page-size-one request returned HTTP 200, one row, and no continuation in the body or headers. The service reported zero for both total records and total pages in that response. | This initial run did not expose continuation; the later page-size-one follow-up below verified it for the module, not the native UI. |
| eDiscovery | The cmdlet returned two case objects. Filtering by one returned ID selected that case. A second verified session on the same source revision returned a JSON object with a two-element `value` array. | Other envelope and filter shapes remain unverified here. |

The reconnect fixture covers a rejection during validation. The live run exercised rejection during setup and subsequent service reads. PrivateSession, native passkeys, Windows and macOS profile reuse, Manual cookie input, a successful prepared WebSession sign-in, broker SSO and cross-tenant identity verification remain unqualified in the lab.

On `320a4d43d4be241fad5ad69a8f3796411a5cc09c`, `Get-PurviewAuditSearchResult -PageSize 1` returned page 0 with one row and no continuation. The same-page summary matched, both identity verdicts stayed verified, and the connection revision and web session stayed the same. The offline fixture verifies that an explicit page size and an opaque continuation reach the same route unchanged. This run did not expose a token; the later follow-up below did.

A read-only fallback check at `cd9bb3cc018b8e9db6eec6469e9d35a37da6015d` again returned one portal row with no continuation. The documented Microsoft Graph audit-query list returned HTTP 403 using the token from the same verified portal session. No permissions were added and no search jobs were created. [Graph audit query list](https://learn.microsoft.com/en-us/graph/api/security-auditcoreroot-list-auditlogqueries?view=graph-rest-1.0)

After submitting one unfiltered audit search in the approved lab, the public cmdlet qualified live continuation at `8bccd90`. Both account and tenant were verified on the same PowerShell session for both reads. At page size one, the first response returned one job and a continuation token. Passing that token unchanged returned a different job and no continuation. The summary preserved the first page object. The service reported page number, total count and total pages as zero on both responses. Use `HasMorePages` and `ContinuationToken` to advance. Treat the numeric counters as service-reported metadata. The receipt contains no job identifiers, query results or token values.

The M365Internals port at `c4fd120cb3ddc0ecb636f776c5eade0b45f8ec59` adapts candidate-session isolation, native profile-path resolution and same-session identity verification to the admin portal. That revision validated the admin portal verifier offline. The later [shared MCP lab smoke](https://github.com/MSCloudInternals/M365Internals/blob/727b50ad6c3e5af1e8d27f6800e73f0158cac8f7/mcp/README.md#lab-qualification) verified an M365 passkey session and the retained Purview Edge session on Linux. It did not qualify Windows SSO or cold browser sign-in.

## Windows workload qualification receipts

Both receipts used Windows, PowerShell 7.7.0, Edge 158.0.4370.45 and source revision `f9f5bdbe16cd49d0c2559b211dd63c743c97193b`. Independent identity checks matched the verified principal and resource tenant.

### Communication Compliance, Insider Risk and app retention reads

| Read | Observed result |
| --- | --- |
| Communication Compliance policies | HTTP 403 |
| Communication Compliance notice templates | HTTP 403 |
| Insider Risk policies | HTTP 403 |
| App retention | HTTP 200 with `ResultData` set to null. The public cmdlet returned one envelope and zero observed policy records. |

The three HTTP 403 responses leave populated read coverage open. App retention still needs a populated comparison to determine whether the cmdlet has a response-shape defect.

### Endpoint DLP path exclusion preflight

The backing read returned HTTP 200 with one configuration record containing 23 settings. The backing response and public cmdlet reads agreed on the single Windows exclusion and the default toggle. The web session and connection revision stayed the same.

The proposed literal lab-only path was absent from both the local filesystem and the configuration. The exclusion entries had zero duplicate paths and zero extra fields.

#### Live path exclusion add

The operator authorized one literal, disposable Windows exclusion. The run used Windows, PowerShell 7.7.0, Edge 158.0.4370.45 and source revision `f9f5bdbe16cd49d0c2559b211dd63c743c97193b`. The verified lab session read one Windows exclusion and 23 settings before `Set-PurviewEndpointDlpPathExclusion` attempted the add through `Set-PolicyConfig`. The service returned HTTP 403.

An independent read of the page's backing endpoint found zero test entries. Settings and policy groups matched the baseline. The connection remained verified, with the same web session and connection revision. No removal was needed.

#### Live path exclusion retry

The operator reported granting Compliance Administrator to the existing Windows test account before it retried the previously authorized literal add. A fresh session independently matched the approved principal and resource tenant. Effective role membership remained unverified. The retry used PowerShell 7.7.0, Edge 158.0.4370.45 and source revision `f9f5bdbe16cd49d0c2559b211dd63c743c97193b`. `Set-PolicyConfig` returned HTTP 500.

An independent read of the page's backing endpoint found zero test entries. The one baseline Windows exclusion and all 23 settings were intact, and policy groups matched the baseline. The connection remained verified with the same web session and connection revision. No removal was needed. The operator was notified that the temporary role was no longer needed and could be revoked. Revocation remains unverified.

The module HTTP 500 leaves the cause and required permissions undetermined. Path exclusion writes remain in preview. Both add and remove submit the full configuration.

#### Endpoint DLP write evidence by family

| Family | Evidence and posture |
| --- | --- |
| File extension, printer, and removable media groups | Native create, edit, and delete request shapes captured successfully. The Playwright plan repeats each flow with a disposable group, and offline cmdlet tests cover request construction. |
| Windows path exclusions | Preview. A staged native add and row-scoped removal both persisted, with independent PolicyConfig readback confirming restoration. Module adds returned HTTP 403 and 500 in separate runs. The 500 recurred with an exact fresh concurrency token, and readback matched baseline. |
| Mac path exclusions and default path exclusion toggles | Preview. The module has offline coverage. Native saves remain unobserved in the available evidence. |
| Always-on diagnostics | Preview. A module storage-cap increase returned HTTP 500 with a fresh token and unchanged readback. The same native increment and its reversal both persisted, as confirmed by independent reads. Module replay remains open. |
| Unallowed applications and unallowed browsers | Preview. A staged native add and removal persisted for each list. Independent readbacks confirmed exact restoration. Offline cmdlet tests cover construction. Live module replay remains open. |
| Advanced classification | Preview. A module bandwidth-cap increase returned HTTP 500 with a fresh token and unchanged readback. The same native increment and its reversal both persisted, as confirmed by independent reads. Module replay remains open. |
| Evidence collection | Preview. The configured account was already at maximum retention. Qualification needs a disposable evidence store and a reversible supported transition. |
| Network share coverage, onboarded servers, and alert aggregation | Preview. The module writes tenant-wide settings. Qualification needs an isolated tenant or otherwise isolated policy scope with a disposable share, onboarded server, or alert stream for the respective family. |
| File quarantine | Preview. A message-only module write sent two quarantine fields and returned HTTP 200 with an empty `value` array and OData warnings. Independent readback confirmed the original message and destination. A native message update and restore both persisted with the destination fixed. The native Save included all settings and group parameters and their fresh token. The setter now sends that payload and checks a fresh read before returning success. |

The guarded Playwright row actions require one ARIA grid with an explicit `aria-label` matching the section label, one indexed **Name** or **Group name** column, and data cells carrying that column's `aria-colindex`. Edit and Delete require a unique same-row button with a matching `title` or `aria-label`. Disposable Chromium fixtures exercise this markup contract. The live request captures establish the request shapes. Compatibility of the current portal markup with the guarded selectors still needs read-only inspection for all three grids.

The path add and remove use the Endpoint DLP page referer, `settings_appview@scc-runtime`, and `x-servicetype: Ucc` with the admin `InvokeCommand` envelope. The path builder edits the `EndpointDlpGlobalSettingsPsws` array of JSON strings and submits the configuration alongside policy and site groups.

The November 28 native Windows path exclusion Save dispatched `Set-PolicyConfig` via `POST /apiproxy/admin/Beta/{tenant}/InvokeCommand`. Its parameters included `DlpAppGroupsPsws`, `EndpointDlpGlobalSettingsPsws`, and `SiteGroupsPsws` as arrays, and `DlpPrinterGroups`, `DlpRemovableMediaGroups`, `DlpNetworkShareGroups`, `DlpExtensionGroups`, and `ConcurrencyToken` as strings. The module at `c45f5a6` omitted `ConcurrencyToken`. The native response returned HTTP 200 and a top-level `value` array, followed by a PolicyConfig GET. Two independent reads each found 23 settings, one existing Windows exclusion, zero matches for the disposable literal, and unchanged remaining settings and groups. There was no observed change to restore. The application-level result and source of the concurrency token were unclassified in that run.

A follow-up native Save confirmed that the JSON string `ConcurrencyToken` exactly matched `ResultData[0].WhenChangedUTC` from the fresh PolicyConfig read. The dispatched settings omitted the disposable literal, the response was HTTP 200 with `value: []`, and two independent reads matched baseline. This run established the token source and documented a no-op. The module's shared Endpoint DLP payload builder now copies that string from the same record as the settings, preserving its wire precision and time zone.

In the successful Windows path, restricted-app, and browser native runs, the icon-only **Add** control staged each disposable row before **Save**. The requests carried the fresh token and preserved unrelated settings and groups. Each add and restore returned HTTP 200 with `value: []`, and independent reads confirmed both the expected change and exact restoration. Use row-scoped **Delete** for the path and clear the sole checked control on the disposable app or browser row. Record token equality and response shape without exporting token values.

The native list saves and offline projections from the public setters use the same command wrapper, route without query parameters, and top-level parameter types. The native app and browser saves included the Purview `Origin` header, which the module's explicit request builder omits. The captures establish neither exhaustive nested row parity nor a cause for the live HTTP 500s.

For bandwidth, leaving the edited cap field triggered native Save. For diagnostics, the storage-cap field used its own Save button. Both native increments and both reversals sent the fresh token, preserved unrelated settings and groups, and returned HTTP 200 with an empty `value` array and zero warning entries. Independent reads confirmed each increment and exact restoration. The corresponding module attempts returned HTTP 500 and both baselines remained intact.

The existing `endpoint-dlp-settings` Playwright plan opens the page and replays its backing read. Its opt-in automation covers the three group flows. Use manual Network capture for the path save. The opt-in group recorder preserves request header names, HTTP status, and allowlisted response correlation headers even when the body is unavailable. Keep its artifacts private because request bodies and response previews can contain tenant data.

### December 26, 2026 lab qualification — all 13 Endpoint DLP write slices

Following the owner's authorization to lift the write freeze and after PR `#92` (`c75901b`) integrated the `#60`/`#61` PolicyConfig write hardening, all 13 remaining Endpoint DLP write slices were live-qualified on `main` (`de96f10`) using `Connect-PurviewPortal -KeyFilePath` with `Validated=True`, `AccountVerification=Verified`, and `ResourceTenantVerification=Verified`.

- **Baseline and restoration:** Two consecutive independent full `PolicyConfig` snapshots matched byte-for-byte before testing and again after all reversals completed, confirming zero leftover disposable entries and unchanged sibling settings and groups.
- **Write pacing observation:** Back-to-back `Set-PolicyConfig` writes issued within ~1–2 seconds triggered transient Exchange Online `HTTP 500` concurrency errors, and immediate readbacks occasionally lagged replication by 1–3 seconds. Spacing consecutive writes by ~5 seconds and polling independent readback converged cleanly across all 13 slices.
- **Qualified slices (apply, independent readback, restore, and double-read baseline match):**
  1. Windows path exclusions (`Set-PurviewEndpointDlpPathExclusion` / `Remove-PurviewEndpointDlpPathExclusion -Platform Windows`)
  2. Mac path exclusions (`Set-PurviewEndpointDlpPathExclusion` / `Remove-PurviewEndpointDlpPathExclusion -Platform Mac`)
  3. Windows default path toggle (`Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows`, `True → False → True`)
  4. Mac default path toggle (`Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Mac`, `True → False → True`)
  5. Unallowed applications (`Set-PurviewEndpointDlpUnallowedApplication` / `Remove-PurviewEndpointDlpUnallowedApplication`)
  6. Unallowed browsers (`Set-PurviewEndpointDlpUnallowedBrowser` / `Remove-PurviewEndpointDlpUnallowedBrowser`)
  7. Advanced classification bandwidth cap (`Set-PurviewEndpointDlpAdvancedClassificationSetting`, `1000 → 1001 → 1000` MB)
  8. Always-on diagnostics storage cap (`Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting`, `1024 → 1025 → 1024` MB)
  9. File quarantine message (`Set-PurviewDlpFileQuarantineSetting`, message-only update and reversal with fixed destination)
  10. Evidence collection retention (`Set-PurviewEndpointDlpEvidenceCollectionSetting`, `60 → 30 → 60` days; validated allowed set `7, 30, 60`)
  11. Network share coverage (`Set-PurviewEndpointDlpNetworkShareCoverageSetting`, `True → False → True`)
  12. Onboarded servers (`Set-PurviewEndpointDlpOnboardedServerSetting`, `False → True → False`)
  13. Alert aggregation (`Set-PurviewDlpAlertAggregationSetting`, `False → True → False`)

- **Audit history (`de96f10`).** `Get-PurviewAuditSearchResult` and `Get-PurviewAuditSearchSummary` returned zero active portal audit jobs. A historical Graph v1.0 listing attempt returned HTTP 403. The comparison follow-up is closed. PurviewInternals deliberately uses portal-only authentication and does not require Graph API permissions.

## December 26, 2026 sparse workload qualification

Source revision `79bca1f`. The run used PowerShell without a profile and a sequential software-passkey portal session. Portal validation succeeded, the connection account matched the intended lab account, and the portal organization configuration matched the lab domain. The run used portal workload routes without granting Graph API permissions or querying Graph. Counts below are observed record counts. Identifiers and response values that could identify tenant data are omitted.

### Communication Compliance

- `Get-PurviewCommunicationCompliancePolicy` returned one policy with three reviewer entries, one workload entry, and the pending, resolved, and escalated count fields. The portal response had `@odata.context`, `@odata.count`, and `value[1]`.
- `Get-PurviewCommunicationComplianceNoticeTemplate` returned zero records. The portal response had `@odata.context` and `value[0]`. The read-only `Test-PurviewCommunicationComplianceCapability` returned one result with an empty capabilities array.
- These reads captured policy and empty-template evidence through the registered portal routes. The module exposes no Communication Compliance policy or notice-template create/remove pair for those routes. The separate supervisory review cmdlets address a different surface.

### Insider Risk

There is no exported `Get-PurviewInsiderRiskIndicator` at this revision. The portal reads cover both indicator profiles and custom indicators. The module exports no Insider Risk policy, indicator, or tag write cmdlets.

| Getter | Normalized result | Redacted response shape |
| --- | --- | --- |
| `Get-PurviewInsiderRiskPolicy` | 1 policy | Data Insights envelope with `ResultData[1]`. The policy has `Indicators[86]`, `ExtensibleIndicators[0]`, `TenantSettings[1]`, and null `Triggers`, `TriggerInsightGroups`, and `ExtensibleTriggerInsightGroups`. |
| `Get-PurviewInsiderRiskIndicatorProfile` | 5 profiles | Each profile has string `insightType`, `policyScope`, `aggregateFacetType`, `id`, `tenantId`, and `version`, integer `minUserActivityCount` and `maxUserActivityCount`, and four UTC timestamp fields. Four have `dimensions[2]` and one has `dimensions[4]`. |
| `Get-PurviewInsiderRiskCustomIndicator` | 0 custom indicators | Empty normalized result. |
| `Get-PurviewInsiderRiskTag` | 0 tags | Data Insights envelope with `ResultData: null`. |
| `Get-PurviewInsiderRiskTenantStatus` | 1 status | Portal object with three Boolean fields and two integer counts. `isComplianceOnboarded`, `isMdatpOnboarded`, and `complianceAlertsSharing` were all `true`. `supportedMachinesCount` was 9 and `totalMachinesCount` was 160. |

The policy and tag envelopes both included `DataType`, `Database`, `WaterMark`, `Session`, `LastPage`, `TotalResultCount`, `RecordCount`, `ErrorData`, `ResultCode`, and `ResultData`. The policy had a string `WaterMark` and string `ResultCode`. The tag response had a null `WaterMark` and integer `ResultCode`. Profiles used a separate envelope with only `value[5]`.

### eDiscovery

- `Get-PurviewComplianceCase` and `Get-PurviewEDiscoveryCase` returned zero cases at baseline. `Get-PurviewEDiscoveryCaseAdmin` returned zero case-admin records. The raw compliance-case and case-admin responses each used an Admin API envelope with `value[0]` and an empty warnings array. `Get-PurviewEDiscoveryRoleMapping` returned four mappings, each with one role group.
- Two sequential disposable case runs each completed `New-PurviewComplianceCase`, an independent exact-name readback through `Get-PurviewComplianceCase`, and `Remove-PurviewComplianceCase`. Each run ended with two independent reads with zero cases and an exact match to baseline. `Get-PurviewComplianceCaseMember` is absent from this revision, so per-case membership remains unqualified.
- The live MCP `list_compliance_cases` check was blocked at the bridge operator guard. A normally validated portal connection returned `not_connected` from that guard, which requires identity evidence from the Graph-backed `Get-PurviewConnection -VerifyIdentity` path. The case lifecycle was verified through the portal cmdlets.

### App retention

The public general-purpose cmdlets are `Get-PurviewRetentionPolicy` and `Get-PurviewRetentionRule`. They returned one policy and one rule. The general policy had `Applications[0]`. The app-specific `Get-PurviewAppRetentionPolicy` and `Get-PurviewAppRetentionRule` returned zero records, with raw shapes of `ResultData: null` and `value[0]`, respectively.

With no app policy present, `New-PurviewAppRetentionPolicy -Enabled:$false` attempted to create a disposable policy without adding a rule or specifying applications. The create and the exact-name cleanup call to `Remove-PurviewAppRetentionPolicy` both returned HTTP 500. Two independent reads of both app collections each matched the baseline exactly, with zero policies, zero rules, and no disposable policy. The app-retention write lifecycle remains unqualified.

## December 26, 2026 native Purview UI wire-shape qualification

Read-only browser inspection against the signed-in a test tenant Chromium session (`paseo-browser.service`) on `main` (`612bc20`), with zero Graph API permissions and zero writes:

- **Devices inventory:** Both `GET /apiproxy/mtp/ndr/dlpmachines` and `GET /apiproxy/edlp/dlpInternalApi/api/cloud/dlp/machines` sent `pageIndex=1`, `pageSize=50`, `lookingBackInDays=30`, and `lastPolicyUpdateTime`, returning HTTP 200 with **9 records each** in a **top-level JSON array** (no collection key, no continuation header, and no UI Next control because the count is below `pageSize=50`). Second-page and terminal-page behavior (>50 devices) remain unverified.
- **Audit Search History:** `GET /apiproxy/adtsch/AuditLogSearch` sent `pageSize=150` and returned HTTP 200 with **0 records** in `pageResult`. Confirmed top-level response keys: `pageResult`, `continuationToken`, `pageNumber`, `totalPages`, `pageSize`, `currentPageResultCount`, `resultIndexOffset`, `totalCount`, and `auditSearchRequestMetadata`. `continuationToken` was empty, `x-ms-continuationtoken` was absent in both directions, and no UI Next control appeared.
- **Communication Compliance notice templates:** The UI displayed “No data available.” The native request returned HTTP 200 with top-level keys `@odata.context` and `value` (**0 templates**), matching the portal cmdlet read.

## December 26, 2026 seeded fixtures and app retention qualification

Created three persistent lab fixtures in a test tenant through the signed-in Purview Chromium UI (`9a7ee76`, zero Graph API permissions) and verified populated reads and App Retention CRUD through the portal-only PowerShell cmdlets:

- **Communication Compliance notice template (`PurviewInternals Lab Notice Template`):**
  - Native UI `POST /apiproxy/gws/CommsComplianceService/api/v1/Supervision/CommunicationTemplate` and `GET /apiproxy/gws/CommsComplianceService/api//v1/Supervision/CommunicationTemplate?$top=...` both returned HTTP 200.
  - `Get-PurviewCommunicationComplianceNoticeTemplate` returned **1 template** matching the fixture (`Id`, `Name`, `DisplayName`, `Description`, `SecondaryKey` strings; `CreatedDateTime`, `LastModifiedDateTime` `DateTime`; `Raw` includes `IssuanceSubject`, `IssuanceContent`, `IssuingOfficer`, `CcRecipients`, `BccRecipients`).
- **Audit Search job (`PurviewInternals Lab Audit Search`):**
  - One-day `SensitivityLabelApplied` search completed cleanly with 0 matching events.
  - `Get-PurviewAuditSearchResult` and `Get-PurviewAuditSearchSummary` each returned **1 history record** with integer counts and `DateTime` bounds.
- **App Retention policy (`PurviewInternals Lab App Retention`) and module CRUD:**
  - Native UI dispatched `New-AppRetentionCompliancePolicy` (`Name`, `Comment`, `Applications`, `ExchangeLocation`, `Enabled`, `RestrictiveRetention`) and `New-AppRetentionComplianceRule` (`Name`, `Policy`, `ExpirationDateOption`, `RetentionDuration`, `RetentionComplianceAction`) to `/apiproxy/admin/Beta/{tenant}/InvokeCommand` (both HTTP 200).
  - `Get-PurviewAppRetentionPolicy` returned **1 policy** matching the fixture (`Applications` = `User:MicrosoftPlanner`, `ExchangeLocation` array, `Enabled` = `true`, `HasRules` = `true`).
  - Live module CRUD verified on `9a7ee76`: disposable `New-PurviewAppRetentionPolicy -PassThru` with `-Applications @('User:MicrosoftPlanner')` and `-AdditionalParameters @{ ExchangeLocation = @('<lab-account>'); RestrictiveRetention = $false }` succeeded with verified readback, and `Remove-PurviewAppRetentionPolicy` transitioned the disposable policy cleanly to `Mode=PendingDeletion` while leaving the persistent lab fixture intact (`Mode=Enforce`, `Status=Success`).

## December 31, 2026 compliance case list verification

At `c791f86`, both `Get-PurviewComplianceCase` and `Get-PurviewEDiscoveryCase` returned zero cases. A clean MCP build using software-passkey sign-in and the existing operator and tenant checks returned zero items for `purview_list_compliance_cases` (page 1, page size 5). This run used `Get-PurviewConnection -VerifyIdentity`. It did not establish portal-only identity verification.

After creating one empty disposable case, the Admin lookup matched its exact name and active status. The eDiscovery list contained one case with the same name. A new MCP session returned one schema-valid item with that name, active status, a nonempty ID and `limitReached=false`. The test checked ID presence only. After removal, both PowerShell inventories returned zero cases on two successive checks.

A separate `Get-ComplianceCaseMember` request through the portal Admin API for an absent case returned HTTP 403. That response establishes neither the reason for denial nor the membership of an existing case. Per-case membership and restricted visibility remain open.

### Case permissions comparison

In two separate lab runs (`b27d566` and `ff97b91`), the verified operator created one empty case from an empty baseline. In each run the Admin and eDiscovery inventories matched the exact case name. Admin `Identity` matched the portal `id` ignoring case. After removal both inventories returned zero cases on two successive checks.

- At `b27d566`, the portal Admin API returned HTTP 403 for `Get-ComplianceCaseMember -Case <name>` while the case was active.
- At `ff97b91`, **Case settings → Permissions** showed the operator under Users and no rows under Role groups. The portal used `GET /api/compliancecasemember/get?caseId=<id>` with the portal `id`. Three responses each contained a single-element array whose email matched the operator. The row in the first response reported `RecipientType=MailUser` and `RecipientTypeDetails=UserMailbox`.
- A separate PowerShell probe using `Invoke-PurviewPageRequest` with the portal case ID, referer path `/ediscovery` and client page `ediscovery@scc` returned a forbidden error. The cause remains unknown.

The user comparison covers one visible user. Response completeness and restricted visibility remain open.

### Role mappings and case assignments

At `f0c6401`, `Get-PurviewEDiscoveryRoleMapping` returned four mappings, each with one link to the same built-in group. All four role IDs resolved individually against 134 role definitions. The linked group matched by ID and name among 88 groups, and its role list contained each mapped ID and name.

Searching all 88 groups for those role IDs returned 15, 13, 3 and 3 groups respectively in mapping order. A mapping therefore cannot serve as a complete inventory of groups containing that role. Neither read establishes individual access.

The [two-case comparison](../docs/purview-read-endpoints.md#cases-for-a-role-group) tested a different relationship. Adding a memberless Review group to one case in the portal changed the group-filtered Standard case count from zero to one. After both cases were removed, the count returned to zero. Both case inventories were empty and the temporary group was removed. The permissions inventory returned to 88 groups.
