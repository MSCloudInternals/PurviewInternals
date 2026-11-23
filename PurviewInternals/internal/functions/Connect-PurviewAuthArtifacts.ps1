function Connect-PurviewAuthArtifactSet {
    [CmdletBinding()]
    param(
        [string]$EstsAuthCookieValue,

        [string]$SccAuthCookieValue,

        [object[]]$Cookies,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [switch]$SkipValidation,

        [string]$FailureLabel = 'Authentication'
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    if (-not $SccAuthCookieValue -and -not $EstsAuthCookieValue) {
        throw "$FailureLabel failed - no supported authentication cookies were returned."
    }

    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }

    if ($Cookies) {
        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $session.UserAgent = $resolvedUserAgent
        Add-PurviewBrowserCookieJarToSession -WebSession $session -Cookies $Cookies

        $portalCookie = Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost
        if (-not $portalCookie -and $SccAuthCookieValue) {
            $session.Cookies.Add((New-Object System.Net.Cookie('sccauth', $SccAuthCookieValue, '/', 'purview.microsoft.com')))
            $portalCookie = Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost
        }

        if ($portalCookie) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
            return Set-PurviewConnectionSettings -WebSession $session -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserCookies' -AuthFlow 'BrowserSignIn'
        }

        if ($EstsAuthCookieValue -and -not $session.Cookies.GetCookies('https://login.microsoftonline.com/')['ESTSAUTHPERSISTENT']) {
            $session.Cookies.Add((New-Object System.Net.Cookie('ESTSAUTHPERSISTENT', $EstsAuthCookieValue, '/', 'login.microsoftonline.com')))
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        try {
            $null = Invoke-WebRequest -Uri 'https://purview.microsoft.com/' -Method Get -WebSession $session -MaximumRedirection 20 -Headers @{ Referer = 'https://purview.microsoft.com/' } -Debug:$false -Verbose:$false -ErrorAction Stop
        }
        catch {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
            if (-not $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth']) {
                throw "$FailureLabel failed - Purview bootstrap from the browser cookie jar did not produce an sccauth portal cookie."
            }
        }

        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        return Set-PurviewConnectionSettings -WebSession $session -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserEstsCookie' -AuthFlow 'BrowserSignIn'
    }

    if ($SccAuthCookieValue) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        return Set-PurviewConnectionSettings -SccAuth $SccAuthCookieValue -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserCookies' -AuthFlow 'BrowserSignIn'
    }

    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $session.UserAgent = $resolvedUserAgent
    $session.Cookies.Add((New-Object System.Net.Cookie('ESTSAUTHPERSISTENT', $EstsAuthCookieValue, '/', 'login.microsoftonline.com')))

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    try {
        $null = Invoke-WebRequest -Uri 'https://purview.microsoft.com/' -Method Get -WebSession $session -MaximumRedirection 20 -Headers @{ Referer = 'https://purview.microsoft.com/' } -Debug:$false -Verbose:$false -ErrorAction Stop
    }
    catch {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
        if (-not $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth']) {
            throw "$FailureLabel failed - Purview bootstrap from the ESTS cookie did not produce an sccauth portal cookie."
        }
    }

    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch
    return Set-PurviewConnectionSettings -WebSession $session -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserEstsCookie' -AuthFlow 'BrowserSignIn'
}
