function Connect-PurviewPortalByBrowser {
    <#
    .SYNOPSIS
    Connects to the Microsoft Purview portal through a visible browser.

    .DESCRIPTION
    Opens a dedicated Chromium profile for interactive sign-in. A later invocation
    with the same browser and profile can reuse that profile's sign-in state.
    Connect-PurviewPortal also offers Manual and WebSession parameter sets.

    If sign-in offers a passkey, select and approve it through the normal browser
    or operating system prompt. Broker SSO requires a supported Purview transport
    outside this command.

    .PARAMETER BrowserPath
    Selects a trusted Chromium browser executable or launcher. Windows and Linux
    have automatic discovery. Use an explicit executable path on macOS.

    .PARAMETER ProfilePath
    Selects a dedicated persistent browser profile directory. PowerShell resolves
    relative paths and filesystem drives to an absolute directory before launch.
    Reuse the same directory with the same browser for warm sign-in. For a
    persistent profile on macOS, supply this directory with BrowserPath.

    .PARAMETER PrivateSession
    Uses a temporary browser profile and takes precedence over ProfilePath.
    Automatic removal is limited to attempts that end before browser launch.
    Once launch is attempted, the module leaves the profile on disk for manual
    cleanup. A successful connection can still be used in this PowerShell process.
    Close any dedicated window for that attempt before reconnecting. Remove only
    the exact module-created directory once you have verified it is no longer in
    use. It is under the system temporary folder and starts with
    PurviewInternals-Browser-. Leave unidentified directories in place.

    .PARAMETER Username
    Supplies a browser sign-in hint. Confirm the selected account in the browser.

    .PARAMETER TenantId
    Supplies an optional tenant routing selector. Account and resource-tenant
    verification require separate evidence tied to the module session.

    .PARAMETER TimeoutSeconds
    Sets the shared time budget for browser startup, sign-in and startup recovery.
    Browser cleanup has a separate bounded wait.

    .PARAMETER SkipValidation
    Skips the optional portal validation probes. Ordinary session setup can still
    occur. Use Get-PurviewConnection -Status to view the module's local state.

    .PARAMETER ResetProfile
    Compatibility switch that stops execution before accessing any profile.
    Use PrivateSession or choose a new dedicated ProfilePath for a fresh sign-in.

    .PARAMETER ClientVersion
    Overrides the portal client version used by the connection.

    .PARAMETER UserAgent
    Overrides the user agent used for supported browser and portal requests.

    .EXAMPLE
    Connect-PurviewPortalByBrowser -ProfilePath (Join-Path $HOME 'PurviewBrowserProfile')

    Use a dedicated profile. Repeat with the same browser and profile to check
    whether the browser can reuse sign-in state.

    .EXAMPLE
    Connect-PurviewPortalByBrowser -PrivateSession

    Sign in through a temporary profile. Get-PurviewConnection -Status can report
    a local connection even when the browser profile is temporary.

    .LINK
    Get-PurviewConnection

    .LINK
    Disconnect-PurviewPortal
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Username,

        [string]$TenantId,

        [string]$ClientVersion,

        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [string]$BrowserPath,

        [string]$ProfilePath,

        [switch]$ResetProfile,

        [switch]$PrivateSession,

        [string]$UserAgent,

        [switch]$SkipValidation
    )

    $connectionGuard = @{
        Epoch = $script:purviewDisconnectEpoch
        ConnectionRevision = $script:purviewConnectionRevision
    }
    $DebugPreference = 'SilentlyContinue'
    $browserAuth = Invoke-PurviewBrowserAuthentication -Username $Username -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent
    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $connection = Connect-PurviewAuthArtifactSet -EstsAuthCookieValue $browserAuth.EstsAuthCookieValue -SccAuthCookieValue $browserAuth.SccAuthCookieValue -Cookies $browserAuth.Cookies -BrowserPath $browserAuth.BrowserPath -BrowserProfilePath $browserAuth.ProfilePath -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -FailureLabel 'Browser sign-in' -ConnectionGuard $connectionGuard
        # The successful setter advances the revision. A disconnect still invalidates its result.
        Assert-PurviewConnectionNotDisconnected -Epoch $connectionGuard.Epoch
    }
    catch [OperationCanceledException] {
        $ErrorActionPreference = 'Stop'
        throw $_
    }

    if ($connection -and [object]::ReferenceEquals($connection, $script:purviewPortalConnection) -and
        $browserAuth.BrowserPath -and [System.IO.Path]::IsPathFullyQualified($browserAuth.BrowserPath) -and
        $browserAuth.ProfilePath -and [System.IO.Path]::IsPathFullyQualified($browserAuth.ProfilePath)) {
        $script:purviewRetainedBrowserProfile = @{
            Connection = $connection
            WebSession = $script:purviewPortalSession
            BrowserPath = [string]$browserAuth.BrowserPath
            ProfilePath = [string]$browserAuth.ProfilePath
        }
        $connection.HasRetainedBrowserProfile = $true
    }

    return Copy-PurviewJsonValue -Value $connection
}
