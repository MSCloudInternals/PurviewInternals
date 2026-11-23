# Parrot browser sign-in qualification

Use this procedure when the operator is present, the expected lab account and resource tenant have been agreed privately, and other sign-in flows have ended. Open a visible terminal from the normal Parrot desktop. In the reviewed worktree, open a fresh `pwsh -NoProfile` in that terminal with transcription and tracing off. Run the block once. The module launches its dedicated Linux browser window on that desktop and leaves the resulting connection in the same PowerShell session.

Use the window that opens from this run for any prompts. Browser tools connected to another Edge profile may continue to show only the already signed-in window. If the dedicated window cannot be seen, stop and check the desktop session before scheduling another attempt.

```powershell
$DebugPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$phase = 'Import'
$status = $null
try {
    Import-Module ./PurviewInternals/PurviewInternals.psd1 -ErrorAction Stop
    $phase = 'BrowserSignIn'
    $null = Connect-PurviewPortal -SkipValidation -ErrorAction Stop 6>$null
    $status = Get-PurviewConnection -Status -ErrorAction Stop
    $outcome = if ($status.Connected) { 'Connected' } else { 'Disconnected' }
}
catch {
    $outcome = switch (($_.FullyQualifiedErrorId -split ',', 2)[0]) {
        'PurviewBrowserSignInCancelled' { 'Cancelled' }
        'PurviewBrowserEndpointUnavailable' { 'EndpointUnavailable' }
        'PurviewBrowserSignInTimedOut' { 'TimedOut' }
        'PurviewBrowserDefaultProfileUnsafe' { 'ProfileUnavailable' }
        default { 'Failed' }
    }
}
[pscustomobject]@{ Phase = $phase; Outcome = $outcome; Status = $status } |
    ConvertTo-Json -Depth 3
```

In the visible browser, complete the normal sign-in prompts for the approved account. If the Purview account menu and selected organization are both visible in that window, compare each with the approved values. Cancel on a mismatch or unexpected consent. If the browser closes before either check is possible, record that check as unknown. Share only the JSON report and a match, mismatch, or unknown outcome for each visible check.

`EndpointUnavailable` means the browser endpoint accepted a startup check and later refused a connection. It leaves the cause of the window loss unknown. Review the outcome with the operator before retrying.

`-SkipValidation` leaves optional session validation out of this first sign-in check. Ordinary session setup can still occur. `Connected` describes local module state. `HasRetainedBrowserProfile` describes the sign-in profile's lifetime. Account and resource-tenant verification both remain `Unknown` in module output. A browser observation alone leaves the module's session binding unproven. Keep this run to sign-in and status. Device and audit reads wait for independent account and resource-tenant evidence tied to the module session.

For a separate two-run profile reuse check, use the same dedicated profile from two fresh PowerShell sessions on the same desktop. Complete the first run and wait for it to finish before starting the second. Use the same approved account and resource tenant for both runs. The dedicated profile can use an approved account different from the everyday browser's account. Record only whether the second run reused browser sign-in or prompted again, the status JSON, and the match, mismatch, or unknown UI checks. Run the default Browser mode both times. PrivateSession gets a separate temporary profile and is outside this reuse check. A prompt-free second run demonstrates dedicated-profile reuse, while module identity verification still requires its own evidence.

For the offline read fixture, run `pwsh -NoProfile -NonInteractive -File ./build/test-purview-read-qualification.ps1` in a separate process. The fixture uses synthetic identities and stubbed reads. Its output describes device paging and audit history shape without certifying live account or tenant identity.
