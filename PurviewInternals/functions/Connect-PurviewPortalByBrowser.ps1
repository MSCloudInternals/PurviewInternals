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

        [switch]$SkipValidation,

        [string]$ExpectedUsername,

        [guid]$ExpectedTenantId
    )

    $identityParameters = Get-PurviewConnectionIdentityParameters -BoundParameters $PSBoundParameters
    $DebugPreference = 'SilentlyContinue'
    $browserAuth = Invoke-PurviewBrowserAuthentication -Username $Username -TimeoutSeconds $TimeoutSeconds -BrowserPath $BrowserPath -ProfilePath $ProfilePath -ResetProfile:$ResetProfile -PrivateSession:$PrivateSession -UserAgent $UserAgent
    return Connect-PurviewAuthArtifactSet -EstsAuthCookieValue $browserAuth.EstsAuthCookieValue -SccAuthCookieValue $browserAuth.SccAuthCookieValue -Cookies $browserAuth.Cookies -BrowserPath $browserAuth.BrowserPath -BrowserProfilePath $browserAuth.ProfilePath -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -SkipValidation:$SkipValidation -FailureLabel 'Browser sign-in' -IdentityParameters $identityParameters
}
