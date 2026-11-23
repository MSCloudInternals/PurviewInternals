function Connect-PurviewPortalByBrowser {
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

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $DebugPreference = 'SilentlyContinue'
    $browserAuth = Invoke-PurviewBrowserAuthentication -Username $Username -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    $connection = Connect-PurviewAuthArtifactSet -EstsAuthCookieValue $browserAuth.EstsAuthCookieValue -SccAuthCookieValue $browserAuth.SccAuthCookieValue -Cookies $browserAuth.Cookies -BrowserPath $browserAuth.BrowserPath -BrowserProfilePath $browserAuth.ProfilePath -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -FailureLabel 'Browser sign-in'
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch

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

    return $connection
}
