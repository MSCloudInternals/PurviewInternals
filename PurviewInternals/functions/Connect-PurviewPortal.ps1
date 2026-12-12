function Connect-PurviewPortal {
    <#
    .SYNOPSIS
    Connects the current PowerShell process to the Microsoft Purview portal.

    .DESCRIPTION
    The default Browser parameter set opens a visible browser with a dedicated
    Chromium profile. A later invocation with the same browser and profile can
    reuse that profile's sign-in state. The Manual and WebSession parameter sets
    accept existing authentication or session state from the caller.

    If sign-in offers a passkey, select and approve it through the normal browser
    or operating system prompt. Broker SSO requires a supported Purview transport
    outside this command.

    .PARAMETER SSO
    Uses browser-managed sign-in with a dedicated SSO profile. Specify -Visible
    and -TenantId with a tenant GUID. Default validation checks the candidate
    session's Graph organization before publication. Verify the account separately.

    .PARAMETER Visible
    Required with SSO. Complete any sign-in prompts in the browser.

    .PARAMETER ResetWebSession
    Validates a new web session from the active portal session and releases
    retained browser profile access on success. Verify identity again afterward.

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
    Visible SSO requires a nonempty GUID for -TenantId. Other connection modes
    that accept -TenantId use it as an optional tenant routing selector.
    Verify the account and resource tenant against the active session.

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

    .PARAMETER SccAuth
    Uses an existing sccauth value supplied by the caller in the Manual parameter set.

    .PARAMETER WebSession
    Uses an existing WebRequestSession in the WebSession parameter set.
    Reconnect priming and validation require an independent cookie container.

    .EXAMPLE
    Connect-PurviewPortal -ProfilePath (Join-Path $HOME 'PurviewBrowserProfile')

    Use a dedicated profile. Repeat with the same browser and profile to check
    whether the browser can reuse sign-in state.

    .EXAMPLE
    Connect-PurviewPortal -PrivateSession

    Sign in through a temporary profile. Get-PurviewConnection -Status can report
    a local connection even when the browser profile is temporary.

    .LINK
    Get-PurviewConnection

    .LINK
    Disconnect-PurviewPortal
    #>
    [CmdletBinding(DefaultParameterSetName = 'Browser')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$TenantId,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$ClientVersion,

        [Parameter(ParameterSetName = 'Browser')]
        [string]$Username,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [ValidateRange(30, 1800)]
        [int]$TimeoutSeconds = 300,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [string]$BrowserPath,

        [Parameter(ParameterSetName = 'SSO')]
        [Parameter(ParameterSetName = 'Browser')]
        [string]$ProfilePath,

        [Parameter(ParameterSetName = 'Browser')]
        [Alias('Reset')]
        [switch]$ResetProfile,

        [Parameter(ParameterSetName = 'Browser')]
        [switch]$PrivateSession,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [string]$UserAgent,

        [Parameter(ParameterSetName = 'Browser')]
        [Parameter(ParameterSetName = 'Manual')]
        [Parameter(ParameterSetName = 'WebSession')]
        [switch]$SkipValidation,

        [Parameter(ParameterSetName = 'SSO')]
        [switch]$SSO,

        [Parameter(ParameterSetName = 'SSO')]
        [switch]$Visible,

        [Parameter(Mandatory, ParameterSetName = 'ResetWebSession')]
        [switch]$ResetWebSession
    )

    switch ($PSCmdlet.ParameterSetName) {
        'SSO' {
            $ErrorActionPreference = 'Stop'
            if (-not $SSO -or -not $Visible) { throw 'Specify -SSO -Visible with -TenantId.' }
            if ($TenantId -cnotmatch '\A[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z' -or [guid]$TenantId -eq [guid]::Empty) {
                throw 'SSO requires a tenant GUID in -TenantId.'
            }
            if (-not $PSBoundParameters.ContainsKey('TimeoutSeconds')) { $TimeoutSeconds = 180 }
            $launch = @{
                SSO = $true
                Visible = $Visible
                SsoTenantId = $TenantId
                TimeoutSeconds = $TimeoutSeconds
                BrowserPath = $BrowserPath
                ProfilePath = $ProfilePath
                UserAgent = $UserAgent
            }
            return Connect-PurviewBrowserSession -Launch $launch -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation
        }
        'ResetWebSession' {
            return Invoke-PurviewIsolatedConnection -Settings @{
                ResetWebSession = $ResetWebSession
                ConnectionGuard = @{
                    Epoch = $script:purviewDisconnectEpoch
                    ConnectionRevision = $script:purviewConnectionRevision
                }
            }
        }
        'Manual' {
            return Set-PurviewConnectionSettings -SccAuth $SccAuth -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation
        }
        'WebSession' {
            return Set-PurviewConnectionSettings -WebSession $WebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -AuthSource 'WebSession'
        }
        default {
            return Connect-PurviewPortalByBrowser -Username $Username -TenantId $TenantId -ClientVersion $ClientVersion -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent -SkipValidation:$SkipValidation
        }
    }
}
