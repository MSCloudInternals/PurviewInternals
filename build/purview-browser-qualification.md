# Parrot browser sign-in qualification

Use this procedure when the operator is present and the expected lab account and resource tenant have been agreed privately. Open a fresh `pwsh -NoProfile` in the reviewed worktree with transcription and tracing off. Run the block below in that shell. It uses the module's dedicated Linux browser profile, reports fixed outcomes, and leaves the PowerShell connection available for inspection with `Get-PurviewConnection -Status`.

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
        'PurviewBrowserSignInTimedOut' { 'TimedOut' }
        'PurviewBrowserDefaultProfileUnsafe' { 'ProfileUnavailable' }
        default { 'Failed' }
    }
}
[pscustomobject]@{ Phase = $phase; Outcome = $outcome; Status = $status } |
    ConvertTo-Json -Depth 3
```

In the visible browser, complete the normal sign-in prompts for the approved account. If the Purview account menu and selected organization are both visible in that window, compare each with the approved values. Cancel on a mismatch or unexpected consent. If the browser closes before either check is possible, record that check as unknown. Share only the JSON report and a match, mismatch, or unknown outcome for each visible check.

`-SkipValidation` leaves optional session validation out of this first sign-in check. Ordinary session setup can still occur. `Connected` describes local module state. `HasRetainedBrowserProfile` describes the sign-in profile's lifetime. Account and resource-tenant verification both remain `Unknown` in module output. A browser observation alone leaves the module's session binding unproven. Keep this run to sign-in and status. Device and audit reads wait for independent account and resource-tenant evidence tied to the module session.

For the offline read fixture, run `pwsh -NoProfile -NonInteractive -File ./build/test-purview-read-qualification.ps1` in a separate process. The fixture uses synthetic identities and stubbed reads. Its output describes device paging and audit history shape without certifying live account or tenant identity.
