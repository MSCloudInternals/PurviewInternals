function Connect-PurviewBrowserSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Launch,
        [string]$TenantId,
        [string]$ClientVersion,
        [string]$UserAgent,
        [switch]$SkipValidation
    )

    $connectionGuard = @{
        Epoch = $script:purviewDisconnectEpoch
        ConnectionRevision = $script:purviewConnectionRevision
    }
    $DebugPreference = 'SilentlyContinue'
    $browserAuth = Invoke-PurviewBrowserAuthentication @Launch
    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($Launch.SSO) {
            if (-not $browserAuth.SccAuthCookieValue -or -not $browserAuth.Cookies) {
                throw 'Browser SSO requires a Purview portal sign-in.'
            }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.UserAgent = Get-PurviewDefaultUserAgent
            Add-PurviewBrowserCookieJarToSession -WebSession $session -Cookies $browserAuth.Cookies
            if (-not (Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost)) {
                throw 'Browser SSO requires a Purview portal sign-in.'
            }
            $connection = Invoke-PurviewIsolatedConnection -BrowserSession -Settings @{
                WebSession = $session
                ConnectionGuard = $connectionGuard
                TenantId = $TenantId
                UserAgent = $session.UserAgent
                ClientVersion = $ClientVersion
                BrowserPath = $browserAuth.BrowserPath
                BrowserProfilePath = $browserAuth.ProfilePath
                AuthSource = 'BrowserCookies'
                AuthFlow = if ($Launch.Visible) { 'BrowserSsoVisible' } else { 'BrowserSsoHeadless' }
                VerifySsoTenant = $true
            }
        }
        else {
            $connection = Connect-PurviewAuthArtifactSet -EstsAuthCookieValue $browserAuth.EstsAuthCookieValue -SccAuthCookieValue $browserAuth.SccAuthCookieValue -Cookies $browserAuth.Cookies -BrowserPath $browserAuth.BrowserPath -BrowserProfilePath $browserAuth.ProfilePath -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -FailureLabel 'Browser sign-in' -ConnectionGuard $connectionGuard
        }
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
            SsoManaged = [bool]$browserAuth.SsoManaged
            Connection = $connection
            WebSession = $script:purviewPortalSession
            BrowserPath = [string]$browserAuth.BrowserPath
            ProfilePath = [string]$browserAuth.ProfilePath
        }
        $connection.HasRetainedBrowserProfile = $true
    }

    return Copy-PurviewJsonValue -Value $connection
}
