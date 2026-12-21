function Connect-PurviewAuthArtifactSet {
    [CmdletBinding()]
    param(
        [string]$EstsAuthCookieValue,

        [Microsoft.PowerShell.Commands.WebRequestSession]$EstsWebSession,

        [Microsoft.PowerShell.Commands.WebRequestSession]$PortalWebSession,

        [string]$SccAuthCookieValue,

        [object[]]$Cookies,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [string]$AuthSource,

        [string]$AuthFlow = 'BrowserSignIn',

        [switch]$SkipValidation,

        [string]$FailureLabel = 'Authentication',

        [hashtable]$ConnectionGuard = @{
            Epoch = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
        }
    )

    if (-not $PortalWebSession -and -not $EstsWebSession -and -not $SccAuthCookieValue -and -not $EstsAuthCookieValue) {
        throw "$FailureLabel failed - no supported authentication cookies were returned."
    }

    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }

    if ($PortalWebSession) {
        $resolvedAuthSource = if (-not [string]::IsNullOrWhiteSpace($AuthSource)) { $AuthSource } else { 'PortalCookies' }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return Set-PurviewConnectionSettingsCore -ConnectionGuard $ConnectionGuard -WebSession $PortalWebSession -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource $resolvedAuthSource -AuthFlow $AuthFlow
    }

    if ($EstsWebSession -or ($EstsAuthCookieValue -and -not $Cookies -and -not $SccAuthCookieValue -and $AuthFlow -ne 'BrowserSignIn')) {
        $session = if ($EstsWebSession) {
            $EstsWebSession
        }
        else {
            $newSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $newSession.UserAgent = $resolvedUserAgent
            $newSession
        }

        if (-not [string]::IsNullOrWhiteSpace($EstsAuthCookieValue)) {
            $existingEsts = $session.Cookies.GetCookies('https://login.microsoftonline.com/')
            foreach ($cookieName in @('ESTSAUTH', 'ESTSAUTHPERSISTENT')) {
                if (-not $existingEsts[$cookieName] -or [string]::IsNullOrWhiteSpace([string]$existingEsts[$cookieName].Value)) {
                    Add-PurviewAuthCookie -WebSession $session -Name $cookieName -Value $EstsAuthCookieValue -Domain 'login.microsoftonline.com'
                }
            }
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        $completeParams = @{
            WebSession = $session
            UserAgent  = $resolvedUserAgent
        }
        if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            $completeParams.TenantId = $TenantId
        }
        if ($AuthFlow -ne 'TemporaryAccessPass' -or -not (Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost)) {
            $session = Complete-PurviewPortalSignIn @completeParams
        }

        $resolvedAuthSource = if (-not [string]::IsNullOrWhiteSpace($AuthSource)) { $AuthSource } else { 'ESTSAUTHPERSISTENT' }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return Set-PurviewConnectionSettingsCore -ConnectionGuard $ConnectionGuard -WebSession $session -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource $resolvedAuthSource -AuthFlow $AuthFlow
    }

    if ($Cookies) {
        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $session.UserAgent = $resolvedUserAgent
        Add-PurviewBrowserCookieJarToSession -WebSession $session -Cookies $Cookies

        $portalCookie = Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost
        if (-not $portalCookie -and $SccAuthCookieValue) {
            Add-PurviewAuthCookie -WebSession $session -Name 'sccauth' -Value $SccAuthCookieValue -Domain 'purview.microsoft.com'
            $portalCookie = Find-PurviewSessionCookie -WebSession $session -Name 'sccauth' -EnsurePurviewHost
        }

        if ($portalCookie) {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            return Set-PurviewConnectionSettingsCore -ConnectionGuard $ConnectionGuard -WebSession $session -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $resolvedUserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserCookies' -AuthFlow 'BrowserSignIn'
        }

        if ($EstsAuthCookieValue -and -not $session.Cookies.GetCookies('https://login.microsoftonline.com/')['ESTSAUTHPERSISTENT']) {
            Add-PurviewAuthCookie -WebSession $session -Name 'ESTSAUTHPERSISTENT' -Value $EstsAuthCookieValue -Domain 'login.microsoftonline.com'
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        try {
            Invoke-PurviewCookiePrimingRequest -WebSession $session -Bootstrap
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            if (-not $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth']) {
                throw "$FailureLabel failed - Purview bootstrap from the browser cookie jar did not produce an sccauth portal cookie."
            }
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return Invoke-PurviewIsolatedConnection -BrowserSession -Settings @{
            ConnectionGuard = $ConnectionGuard
            WebSession = $session
            TenantId = $TenantId
            ClientVersion = $ClientVersion
            UserAgent = $resolvedUserAgent
            BrowserPath = $BrowserPath
            BrowserProfilePath = $BrowserProfilePath
            SkipValidation = $SkipValidation
            AuthSource = 'BrowserEstsCookie'
            AuthFlow = 'BrowserSignIn'
        }
    }

    if ($SccAuthCookieValue) {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return Set-PurviewConnectionSettingsCore -ConnectionGuard $ConnectionGuard -SccAuth $SccAuthCookieValue -TenantId $TenantId -ClientVersion $ClientVersion -UserAgent $UserAgent -BrowserPath $BrowserPath -BrowserProfilePath $BrowserProfilePath -SkipValidation:$SkipValidation -AuthSource 'BrowserCookies' -AuthFlow 'BrowserSignIn'
    }

    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $session.UserAgent = $resolvedUserAgent
    Add-PurviewAuthCookie -WebSession $session -Name 'ESTSAUTHPERSISTENT' -Value $EstsAuthCookieValue -Domain 'login.microsoftonline.com'

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    try {
        Invoke-PurviewCookiePrimingRequest -WebSession $session -Bootstrap
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        if (-not $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth']) {
            throw "$FailureLabel failed - Purview bootstrap from the ESTS cookie did not produce an sccauth portal cookie."
        }
    }

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    return Invoke-PurviewIsolatedConnection -BrowserSession -Settings @{
        ConnectionGuard = $ConnectionGuard
        WebSession = $session
        TenantId = $TenantId
        ClientVersion = $ClientVersion
        UserAgent = $resolvedUserAgent
        BrowserPath = $BrowserPath
        BrowserProfilePath = $BrowserProfilePath
        SkipValidation = $SkipValidation
        AuthSource = 'BrowserEstsCookie'
        AuthFlow = 'BrowserSignIn'
    }
}

function Invoke-PurviewIsolatedConnection {
    [CmdletBinding()]
    param(
        [hashtable]$Settings,
        [switch]$BrowserSession
    )

    $guard = $Settings.ConnectionGuard
    $attempt = {
        [CmdletBinding()]
        param()
        Assert-PurviewConnectionNotDisconnected @guard
        Set-PurviewConnectionSettingsCore @Settings -FailureContext $result
    }

    # A normal nested pipeline forwards even caught errors to the caller's
    # -ErrorVariable. Invoke in the same runspace with a separate error pipe.
    $result = @{
        Connection = $null
        ValidationStage = $null
        InputError = $null
    }
    $null = {
        $history = $global:Error
        $previous = if ($history.Count) { $history[0] }
        try {
            $result.Connection = & $attempt -ErrorAction Stop -ErrorVariable attemptErrors
        }
        catch {
            # Only core-selected diagnostics cross the boundary. Never forward
            # exception text, targets or inner exceptions from the transport.
            $result.Connection = $null
        }
        finally {
            Clear-PurviewAuthErrorHistory -Previous $previous
        }
    }.InvokeReturnAsIs()

    if ($null -eq $result.Connection) {
        Assert-PurviewConnectionNotDisconnected @guard
        if ($result.ValidationStage) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new("Purview connection validation failed at $($result.ValidationStage). Reconnect and try again."),
                'PurviewConnectionValidationFailed', 'ConnectionError', $null
            )
        }
        if ($result.InputError) { throw $result.InputError }
        throw 'Purview portal session setup failed.'
    }
    # Browser session ownership is registered by reference before returning a copy.
    if ($BrowserSession) { return $result.Connection }
    return Copy-PurviewJsonValue -Value $result.Connection
}
