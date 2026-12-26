function Add-PurviewBrowserCookieJarToSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [object[]]$Cookies
    )

    foreach ($cookieRecord in @($Cookies)) {
        if ($null -eq $cookieRecord) {
            continue
        }

        $name = [string]$cookieRecord.name
        $value = [string]$cookieRecord.value
        $domain = [string]$cookieRecord.domain
        $path = [string]$cookieRecord.path

        if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($value) -or [string]::IsNullOrWhiteSpace($domain)) {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($path)) {
            $path = '/'
        }

        Add-PurviewAuthCookie -WebSession $WebSession -Name $name -Value $value -Domain $domain -Path $path -Metadata $cookieRecord
    }
}

function Add-PurviewAuthCookie {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The isolated script block reads the cookie parameters in this scope.')]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [string]$Name,
        [string]$Value,
        [string]$Domain,
        [string]$Path = '/',
        $Metadata
    )

    # CookieException can include the original cookie value.
    $result = @{ Failed = $false }
    $null = {
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] }
        try {
            $cookie = [Net.Cookie]::new($Name, $Value, $Path, $Domain)
            # Skip malformed browser cookies instead of silently dropping their restrictions.
            foreach ($flag in 'httpOnly', 'secure') {
                if ($Metadata -is [Collections.IDictionary]) {
                    if (-not ([Collections.IDictionary]$Metadata).Contains($flag)) { continue }
                }
                elseif ($null -eq $Metadata -or $null -eq $Metadata.PSObject.Properties[$flag]) { continue }

                $parsed = ConvertFrom-PurviewBooleanValue $Metadata.$flag
                if ($null -eq $parsed) { return }
                $cookie.$flag = $parsed
            }
            $expires = [double]$Metadata.expires
            if ($expires -gt 0) {
                $cookie.Expires = [DateTimeOffset]::FromUnixTimeSeconds([long][math]::Floor($expires)).UtcDateTime
            }
            $WebSession.Cookies.Add($cookie)
        }
        catch { $result.Failed = $true }
        finally { Clear-PurviewAuthErrorHistory -Previous $previous }
    }.InvokeReturnAsIs()
    if ($result.Failed) { throw 'Purview could not import an authentication cookie.' }
}

function Assert-PurviewAuthenticationHasNoError {
    param($AuthState)

    foreach ($name in 'sErrorCode', 'iErrorCode', 'errorCode', 'error', 'sErrTxt', 'strServiceExceptionMessage') {
        $value = $AuthState.$name
        if ($null -eq $value -or ($value -is [string] -and $value -in '', '0') -or
            (($value -is [int] -or $value -is [long]) -and $value -eq 0)) { continue }
        if ($name -in 'sErrorCode', 'iErrorCode', 'errorCode', 'error') {
            throw "Entra authentication failed. $(Get-PurviewSafeFailureDetail -ServiceCode $value)"
        }
        throw 'Entra authentication failed. Details suppressed.'
    }
}

function Assert-PurviewAuthenticationComplete {
    param($AuthState, [switch]$AllowPendingPage)

    Assert-PurviewAuthenticationHasNoError -AuthState $AuthState
    if ((-not $AllowPendingPage -and $AuthState.pgid) -or $AuthState.arrUserProofs -or $AuthState.urlBeginAuth -or
        $AuthState.bMfaRequired -or $AuthState.MfaRequired -or $AuthState.Success -eq $false) {
        throw 'Entra sign-in still requires an interaction. Complete the MFA or sign-in prompt in the browser.'
    }
}

function Assert-PurviewAuthResponseSuccess {
    param($Response, $AuthState)

    if ($Response.StatusCode -in 200..299) { return }
    Assert-PurviewAuthenticationHasNoError -AuthState $AuthState
    $status = $Response.StatusCode
    if ($status -is [int] -or $status -is [Net.HttpStatusCode]) {
        throw "Entra returned an unsuccessful authentication response (HTTP $([int]$status))."
    }
    throw 'Entra returned an authentication response without a valid HTTP status.'
}

function Test-PurviewAuthCallbackUri {
    param([uri]$Uri)

    return (Test-PurviewAuthPortalOrigin -Uri $Uri) -and $Uri.AbsolutePath -ceq '/' -and -not $Uri.Fragment
}

function Test-PurviewAuthPortalOrigin {
    param([uri]$Uri)

    return $Uri.IsAbsoluteUri -and $Uri.Scheme -eq 'https' -and $Uri.Host -eq 'purview.microsoft.com' -and
        $Uri.Port -eq 443 -and -not $Uri.UserInfo
}

function Assert-PurviewPortalCallbackResponse {
    param($Response)

    $authState = Get-PurviewAuthStateFromResponse -Response $Response
    Assert-PurviewAuthenticationComplete -AuthState $authState
    if ($Response.StatusCode -in 200..299) { return }
    if ($Response.StatusCode -in 307, 308) { throw 'The Purview callback refused a POST-preserving redirect.' }
    if ($Response.StatusCode -notin 301, 302, 303) {
        Assert-PurviewAuthResponseSuccess -Response $Response -AuthState $authState
    }

    $location = Get-PurviewResponseLocation -Response $Response
    $destination = $null
    if (-not $location -or -not [uri]::TryCreate([uri]'https://purview.microsoft.com/', $location, [ref]$destination) -or
        -not (Test-PurviewAuthPortalOrigin -Uri $destination)) {
        throw 'The Purview callback redirected to an unexpected destination.'
    }
    $query = ConvertFrom-PurviewAuthQueryString -Query $destination.Query
    if ('error' -in $query.AllKeys -or 'error_description' -in $query.AllKeys) {
        throw 'The Purview callback reported an authentication error.'
    }
}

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

function ConvertFrom-PurviewAuthQueryString {
    param([string]$Query)

    $parameters = [System.Collections.Specialized.NameValueCollection]::new([StringComparer]::OrdinalIgnoreCase)
    $queryText = $Query -replace '^\?', ''
    if (-not $queryText) { return ,$parameters }

    foreach ($pair in ($queryText -split '&')) {
        $separator = $pair.IndexOf('=')
        if ($separator -lt 0) {
            $parameters.Add([NullString]::Value, [uri]::UnescapeDataString($pair.Replace('+', ' ')))
            continue
        }
        $name = [uri]::UnescapeDataString($pair.Substring(0, $separator).Replace('+', ' '))
        $value = [uri]::UnescapeDataString($pair.Substring($separator + 1).Replace('+', ' '))
        $parameters.Add($name, $value)
    }
    return ,$parameters
}

function Find-PurviewSessionCookie {
    [CmdletBinding()]
    [OutputType([System.Net.Cookie])]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory)]
        [string]$Name,

        [switch]$EnsurePurviewHost
    )

    $candidateUris = @(
        'https://purview.microsoft.com/',
        'https://compliance.microsoft.com/'
    )

    foreach ($candidateUri in $candidateUris) {
        $cookie = $WebSession.Cookies.GetCookies($candidateUri)[$Name]
        if (-not $cookie -or [string]::IsNullOrWhiteSpace([string]$cookie.Value)) {
            continue
        }

        if ($EnsurePurviewHost -and ($cookie.Domain -notmatch '(^|\.)purview\.microsoft\.com$' -or $cookie.Path -ne '/')) {
            $canonicalCookie = New-Object System.Net.Cookie($cookie.Name, [string]$cookie.Value, '/', 'purview.microsoft.com')
            $canonicalCookie.HttpOnly = $cookie.HttpOnly
            $canonicalCookie.Secure = $cookie.Secure
            if ($cookie.Expires -gt [datetime]::MinValue) {
                $canonicalCookie.Expires = $cookie.Expires
            }

            $WebSession.Cookies.Add($canonicalCookie)
            $cookie = $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')[$Name]
        }

        return $cookie
    }

    return $null
}

function Get-PurviewHtmlFormPost {
    param($Response, [uri]$BaseUri)

    if ([string]::IsNullOrWhiteSpace($Response.Content)) { return }
    if (-not $BaseUri) {
        $BaseUri = $Response.BaseResponse.RequestMessage.RequestUri ?? $Response.BaseResponse.ResponseUri
    }

    # Skip comments and raw-text elements so their contents cannot contribute form fields.
    $pattern = @'
(?isx)
    <!-- .*? (?: --> | \z )
  | <(?<raw>script|style|textarea|title|template)\b (?:"[^"]*"|'[^']*'|[^"'>])*>
        .*? (?: </\k<raw>\s*> | \z )
  | <(?<close>/)?(?<tag>form|input)(?=\s|/?>)
        (?<attributes>(?:"[^"]*"|'[^']*'|[^"'>])*)>
  | </?[a-z][a-z0-9:-]*(?=\s|/?>) (?:"[^"]*"|'[^']*'|[^"'>])*>
'@
    $attributePattern = '\s+(?<name>[^\s=/"''<>]+)(?:\s*=\s*(?:"(?<value>[^"]*)"|''(?<value>[^'']*)''|(?<value>[^\s"''=<>]+)))?'
    $form = $null
    foreach ($token in [regex]::Matches($Response.Content, $pattern)) {
        $tag = $token.Groups['tag'].Value
        if (-not $tag) { continue }
        if ($token.Groups['close'].Success) {
            if ($tag -eq 'form' -and $form) {
                $form
                $form = $null
            }
            continue
        }
        if ($tag -eq 'input' -and -not $form) { continue }

        $attributes = @{}
        foreach ($attribute in [regex]::Matches($token.Groups['attributes'].Value, $attributePattern)) {
            $name = $attribute.Groups['name'].Value
            if (-not $attributes.ContainsKey($name)) {
                $attributes[$name] = [Net.WebUtility]::HtmlDecode($attribute.Groups['value'].Value)
            }
        }

        if ($tag -eq 'form') {
            if ($form) { throw 'Authentication returned nested HTML forms.' }
            $action = $null
            if (-not [string]::IsNullOrWhiteSpace($attributes.action)) {
                if ($BaseUri) { $null = [uri]::TryCreate($BaseUri, $attributes.action, [ref]$action) }
                else { $null = [uri]::TryCreate($attributes.action, [UriKind]::Absolute, [ref]$action) }
            }
            $form = [pscustomobject]@{ Action = $action; Fields = @{}; HiddenFields = @{} }
            continue
        }

        if (-not $attributes.name -or $attributes.ContainsKey('form') -or $attributes.ContainsKey('disabled')) { continue }
        if ($form.Fields.ContainsKey($attributes.name)) { throw 'Authentication returned duplicate HTML form fields.' }
        $form.Fields[$attributes.name] = $attributes.value
        if ($attributes.type -eq 'hidden') { $form.HiddenFields[$attributes.name] = $attributes.value }
    }
}

function Test-PurviewPortalCallbackField {
    param([hashtable]$Fields)

    foreach ($name in 'code', 'id_token', 'state', 'session_state') {
        if ($null -eq $Fields -or [string]::IsNullOrWhiteSpace([string]$Fields[$name])) { return $false }
    }
    return $true
}

function Get-PurviewPortalCallbackForm {
    param([object[]]$Forms)

    $candidates = @($Forms | Where-Object {
        $fields = $_.HiddenFields
        (Test-PurviewPortalCallbackField -Fields $fields) -or
            ((Test-PurviewAuthCallbackUri -Uri $_.Action) -and
                ($fields.ContainsKey('code') -or $fields.ContainsKey('id_token') -or $fields.ContainsKey('session_state')))
    })
    if ($candidates.Count -gt 1) { throw 'Authentication returned ambiguous Purview callback forms.' }
    if ($candidates.Count -eq 0) { return }

    $form = $candidates[0]
    if (-not (Test-PurviewAuthCallbackUri -Uri $form.Action) -or $form.Action.Query) {
        throw 'Entra returned an unexpected Purview callback destination.'
    }
    if (-not (Test-PurviewPortalCallbackField -Fields $form.HiddenFields)) {
        throw 'Authentication returned an incomplete Purview callback form.'
    }
    return $form
}

function ConvertFrom-PurviewBase64UrlSegment {
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)]
        [string]$Segment
    )

    $normalizedSegment = $Segment.Replace('-', '+').Replace('_', '/')
    switch ($normalizedSegment.Length % 4) {
        2 { $normalizedSegment += '==' }
        3 { $normalizedSegment += '=' }
    }

    return [Convert]::FromBase64String($normalizedSegment)
}

function Get-PurviewJwtTokenDetail {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$AccessToken
    )

    $segments = $AccessToken.Split('.')
    if ($segments.Count -lt 2) {
        throw 'The supplied access token is not a valid JWT.'
    }

    $header = [System.Text.Encoding]::UTF8.GetString((ConvertFrom-PurviewBase64UrlSegment -Segment $segments[0])) | ConvertFrom-Json -Depth 10
    $payload = [System.Text.Encoding]::UTF8.GetString((ConvertFrom-PurviewBase64UrlSegment -Segment $segments[1])) | ConvertFrom-Json -Depth 20

    $expiresOnUtc = $null
    if ($payload.PSObject.Properties.Name -contains 'exp' -and $payload.exp) {
        $expiresOnUtc = [DateTimeOffset]::FromUnixTimeSeconds([long]$payload.exp).UtcDateTime
    }

    $username = $null
    foreach ($claim in ($payload.preferred_username, $payload.upn, $payload.unique_name)) {
        if ($claim -is [string] -and -not [string]::IsNullOrWhiteSpace($claim)) {
            $username = $claim
            break
        }
    }

    return [pscustomobject]@{
        Header       = $header
        Payload      = $payload
        TenantId     = $payload.tid
        Audience     = $payload.aud
        Username     = $username
        ExpiresOnUtc = $expiresOnUtc
    }
}

function Get-PurviewLoginPageConfig {
    <#
    .SYNOPSIS
        Parses the ESTS $Config JSON block from an Entra sign-in page.
    #>
    [OutputType([pscustomobject], [hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Content,

        [switch]$AsHashtable
    )

    $json = Get-PurviewEntraConfigurationJson -Content $Content
    $result = @{}
    $null = {
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] }
        $document = $null
        try {
            $document = [System.Text.Json.JsonDocument]::Parse($json)
            if ($document.RootElement.ValueKind -ne 'Object') { throw 'Expected an Entra configuration object.' }
            Assert-PurviewUniqueAuthJsonProperty -Element $document.RootElement
            $result.Decoded = ConvertFrom-Json -InputObject $json -Depth 32 -AsHashtable -NoEnumerate -ErrorAction Stop
        }
        catch { $result.Failed = $true }
        finally {
            if ($document) { $document.Dispose() }
            Clear-PurviewAuthErrorHistory -Previous $previous
        }
    }.InvokeReturnAsIs()
    if ($result.Failed) { throw 'Entra login returned malformed configuration JSON or ambiguous configuration fields.' }

    if (-not $AsHashtable) { return [pscustomobject]$result.Decoded }
    $state = @{}
    foreach ($name in $result.Decoded.psbase.Keys) { $state[$name] = $result.Decoded[$name] }
    return $state
}

function Assert-PurviewUniqueAuthJsonProperty {
    param([System.Text.Json.JsonElement]$Element)

    if ($Element.ValueKind -eq 'Object') {
        $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'Ambiguous Entra configuration fields.' }
            Assert-PurviewUniqueAuthJsonProperty -Element $property.Value
        }
    }
    elseif ($Element.ValueKind -eq 'Array') {
        foreach ($item in $Element.EnumerateArray()) { Assert-PurviewUniqueAuthJsonProperty -Element $item }
    }
}

function Get-PurviewEntraConfigurationJson {
    param([string]$Content)

    if ($Content.TrimStart().StartsWith('{')) { return $Content }
    $assignmentMatch = [regex]::Match($Content, '\$Config\s*=\s*\{')
    if (-not $assignmentMatch.Success) {
        throw 'Failed to parse the ESTS page configuration block.'
    }

    $startIndex = $assignmentMatch.Index + $assignmentMatch.Length - 1
    $depth = 0
    $inString = $false
    $isEscaped = $false
    $endIndex = -1

    for ($index = $startIndex; $index -lt $Content.Length; $index++) {
        $character = $Content[$index]

        if ($isEscaped) {
            $isEscaped = $false
            continue
        }

        if ($character -eq '\') {
            if ($inString) {
                $isEscaped = $true
            }

            continue
        }

        if ($character -eq '"') {
            $inString = -not $inString
            continue
        }

        if ($inString) {
            continue
        }

        if ($character -eq '{') {
            $depth++
            continue
        }

        if ($character -eq '}') {
            $depth--
            if ($depth -eq 0) {
                $endIndex = $index
                break
            }
        }
    }

    if ($endIndex -lt $startIndex) {
        throw 'Failed to parse the ESTS page configuration block.'
    }

    return $Content.Substring($startIndex, $endIndex - $startIndex + 1)
}

function Get-PurviewPortalLoginState {
    <#
    .SYNOPSIS
        Starts the Microsoft Purview portal sign-in bootstrap and returns the Entra login state.
    #>
    [OutputType([pscustomobject])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$Username,

        [string]$TenantId,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    $portalUri = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        "https://purview.microsoft.com/?tid=$([uri]::EscapeDataString($TenantId))"
    }
    else {
        'https://purview.microsoft.com/'
    }

    $bootstrapResponse = Invoke-PurviewRedirectCapturingWebRequest -Method Get -Uri $portalUri -Session $WebSession -UserAgent $UserAgent
    $loginUrl = Get-PurviewResponseLocation -Response $bootstrapResponse
    if ([string]::IsNullOrWhiteSpace($loginUrl)) {
        throw 'Failed to determine the purview.microsoft.com sign-in URL.'
    }

    $loginUrl = (Assert-PurviewPasskeyEntraUri (Resolve-PurviewEstsUrl -Url $loginUrl)).AbsoluteUri
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $loginUrl = $loginUrl -replace 'https://login\.microsoftonline\.com/(?:common|organizations)/', "https://login.microsoftonline.com/$TenantId/"
    }

    if (-not [string]::IsNullOrWhiteSpace($Username) -and $loginUrl -notmatch '(?:\?|&)login_hint=') {
        $separator = if ($loginUrl -match '\?') { '&' } else { '?' }
        $loginUrl = $loginUrl + $separator + 'login_hint=' + [uri]::EscapeDataString($Username)
    }

    $loginResponse = Invoke-PurviewEntraPageRequest -Uri $loginUrl -Session $WebSession -UserAgent $UserAgent

    return [pscustomobject]@{
        LoginUrl = $loginUrl
        Response = $loginResponse
        Config   = Get-PurviewLoginPageConfig -Content $loginResponse.Content
    }
}

function Get-PurviewIdentityCookieFingerprint {
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [switch]$BrokerOnly
    )

    if (-not $WebSession) { return }

    $brokerCookies = $WebSession.Cookies.GetCookies([uri]'https://purview.microsoft.com/api/Auth/getToken')
    $brokerCookie = $brokerCookies['sccauth']
    if (-not $brokerCookie -or [string]::IsNullOrWhiteSpace($brokerCookie.Value)) {
        return
    }
    $brokerCookieValue = $brokerCookie.Value
    if ($BrokerOnly) {
        foreach ($cookie in $brokerCookies) {
            if ($cookie.Name -eq 'sccauth' -and
                -not [string]::Equals($cookie.Value, $brokerCookieValue, [StringComparison]::Ordinal)) {
                return
            }
        }
    }
    else {
        $proxyCookie = $WebSession.Cookies.GetCookies([uri]'https://purview.microsoft.com/apiproxy/cpm/v1.0/ApplicationUserContext')['sccauth']
        if (-not $proxyCookie -or $proxyCookie.Value -cne $brokerCookieValue) {
            return
        }
    }
    [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($brokerCookieValue)))
}

function Get-PurviewSessionIdentityEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory)]
        [pscustomobject]$Connection,

        [Parameter(Mandatory)]
        [hashtable]$ConnectionGuard
    )

    $tenantId = [guid]::Empty
    $hasTenantRoute = [guid]::TryParse([string]$Connection.TenantId, [ref]$tenantId) -and
        $tenantId -ne [guid]::Empty -and
        $null -ne $script:purviewPortalHeaders -and
        $script:purviewPortalHeaders['tenantid'] -eq $Connection.TenantId -and
        $script:purviewPortalHeaders['x-tid'] -eq $Connection.TenantId
    $evidence = @{
        Connection = $Connection
        Session = $WebSession
        Revision = $ConnectionGuard.ConnectionRevision
        RefreshedAt = $Connection.RefreshedAt
        TenantId = $Connection.TenantId
        CookieFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $WebSession
        AccountVerification = 'Unknown'
        ResourceTenantVerification = 'Unknown'
    }
    if (-not $evidence.CookieFingerprint) { return $evidence }

    $portalRequest = @{
        WebSession = $WebSession
        SkipConnectionRefresh = $true
        Debug = $false
        Verbose = $false
        ErrorAction = 'Stop'
    }

    $modulePrincipal = [guid]::Empty
    try {
        $headers = Get-PurviewPortalRequestHeader -RefererPath '/settings/application-settings/compliancemanager' -WebSession $WebSession -ErrorAction Stop
        $context = Invoke-PurviewProxyRequest -Path '/cpm/v1.0/ApplicationUserContext' -Headers $headers @portalRequest
        $null = [guid]::TryParse([string]$context.userInfo.id, [ref]$modulePrincipal)
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    }

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    if ($modulePrincipal -eq [guid]::Empty -and -not $hasTenantRoute) {
        return $evidence
    }

    try {
        $response = Invoke-PurviewPortalRequest -Path '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F' -ConnectionGuard $ConnectionGuard @portalRequest
        if ($response.Token -isnot [string] -or [string]::IsNullOrWhiteSpace($response.Token)) {
            return $evidence
        }
        $graphToken = ConvertTo-PurviewGraphSecureToken -Token $response.Token
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return $evidence
    }

    try {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        if ($modulePrincipal -ne [guid]::Empty) {
            try {
                $graphPrincipal = Get-PurviewGraphIdentityId -Resource me -GraphToken $graphToken -ConnectionGuard $ConnectionGuard
                if ($graphPrincipal) {
                    $evidence.AccountVerification = if ($graphPrincipal -eq $modulePrincipal) { 'Verified' } else { 'Mismatch' }
                }
            }
            catch {
                Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            }
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        if ($hasTenantRoute) {
            try {
                $organizationId = Get-PurviewGraphIdentityId -Resource organization -GraphToken $graphToken -ConnectionGuard $ConnectionGuard
                if ($organizationId) {
                    $evidence.ResourceTenantVerification = if ($organizationId -eq $tenantId) { 'Verified' } else { 'Mismatch' }
                }
            }
            catch {
                Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            }
        }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return $evidence
    }
    finally {
        $graphToken.Dispose()
    }
}

function ConvertTo-PurviewGraphSecureToken {
    param([string]$Token)

    $secureToken = [System.Security.SecureString]::new()
    try {
        for ($index = 0; $index -lt $Token.Length; $index++) {
            $secureToken.AppendChar($Token[$index])
        }
        $secureToken.MakeReadOnly()
        return $secureToken
    }
    catch {
        $secureToken.Dispose()
        throw
    }
}

function Get-PurviewGraphIdentityId {
    [CmdletBinding()]
    [OutputType([guid])]
    param(
        [Parameter(Mandatory)][ValidateSet('me', 'organization')][string]$Resource,
        [Parameter(Mandatory)][securestring]$GraphToken,
        [Parameter(Mandatory)][hashtable]$ConnectionGuard
    )

    $graphRequest = @{
        Authentication = 'Bearer'
        Token = $graphToken
        MaximumRedirection = 0
        TimeoutSec = 20
        Debug = $false
        Verbose = $false
        ErrorAction = 'Stop'
    }
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    $response = Invoke-RestMethod -Uri ('https://graph.microsoft.com/v1.0/{0}?$select=id' -f $Resource) @graphRequest
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    if ($Resource -eq 'organization') {
        if ($response -is [array] -or $response.value -isnot [array] -or $response.value.Count -ne 1) { return }
        if ($response.'@odata.nextLink' -or $response.value[0] -is [array]) { return }
        $response = $response.value[0]
    }
    $id = $response.id
    $parsed = [guid]::Empty
    if (($id -is [string] -or $id -is [guid]) -and [guid]::TryParse($id, [ref]$parsed) -and $parsed -ne [guid]::Empty) {
        return $parsed
    }
}

function Get-PurviewTenantDiscoveryCookieFingerprint {
    param([Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)

    $cookieValue = $null
    foreach ($uri in @(
        'https://purview.microsoft.com/apiproxy/cpm/v1.0/ApplicationUserContext'
        'https://purview.microsoft.com/api/Auth/getToken'
    )) {
        $cookies = $WebSession.Cookies.GetCookies([uri]$uri)
        $effectiveCookie = $cookies['sccauth']
        if (-not $effectiveCookie -or [string]::IsNullOrWhiteSpace($effectiveCookie.Value)) {
            return
        }

        if ($null -eq $cookieValue) {
            $cookieValue = $effectiveCookie.Value
        }
        foreach ($cookie in $cookies) {
            if ([string]::Equals($cookie.Name, 'sccauth', [StringComparison]::OrdinalIgnoreCase) -and
                -not [string]::Equals($cookie.Value, $cookieValue, [StringComparison]::Ordinal)) {
                return
            }
        }
    }

    [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($cookieValue)))
}

function Clear-PurviewAuthErrorHistory {
    param($Previous)

    while ($global:Error.Count -gt 0 -and -not [object]::ReferenceEquals($global:Error[0], $Previous)) {
        $global:Error.RemoveAt(0)
    }
}

function Get-PurviewResponseLocation {
    param($Response)

    if ($Response.StatusCode -notin 301, 302, 303, 307, 308) { return }
    $locations = @($Response.Headers.Location)
    if (-not $Response.Headers.Location -and $Response.BaseResponse) {
        $locations = @($Response.BaseResponse.Headers.Location)
    }
    if ($locations.Count -eq 1 -and -not [string]::IsNullOrWhiteSpace([string]$locations[0])) {
        return [string]$locations[0]
    }
}

function Invoke-PurviewIsolatedAuthRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The request and switches are read by the isolated script block in this scope.')]
    param(
        [Parameter(Mandatory)][hashtable]$Request,
        [switch]$Rest,
        [switch]$SessionTransport,
        [switch]$AllowHttpErrorResponse
    )

    $result = @{ Response = $null; Failure = $null }
    $null = {
        # PowerShell can add transport records that ErrorVariable does not capture.
        $previous = if ($global:Error.Count -gt 0) { $global:Error[0] } else { $null }
        $transportErrors = @()
        try {
            $Request.Debug = $false
            $Request.Verbose = $false
            $Request.ErrorAction = 'SilentlyContinue'
            if (-not $Request.ContainsKey('ConnectionTimeoutSeconds')) { $Request.ConnectionTimeoutSeconds = 20 }
            if (-not $Request.ContainsKey('OperationTimeoutSeconds')) { $Request.OperationTimeoutSeconds = 30 }
            if ($Rest) {
                $result.Response = Invoke-RestMethod @Request -ErrorVariable transportErrors
            }
            elseif ($SessionTransport) {
                $result.Response = Invoke-PurviewSessionWebRequest -Request $Request -ErrorVariable transportErrors
            }
            else {
                $Request.SkipHttpErrorCheck = $true
                $result.Response = Invoke-WebRequest @Request -ErrorVariable transportErrors
            }

            $status = $result.Response.StatusCode
            foreach ($record in $transportErrors) {
                if ($record.FullyQualifiedErrorId -eq 'MaximumRedirectExceeded,Microsoft.PowerShell.Commands.InvokeWebRequestCommand' -and
                    $Request.MaximumRedirection -eq 0 -and $status -in 301, 302, 303, 307, 308) {
                    continue
                }
                $result.Failure = Get-PurviewSafeFailureDetail -ErrorRecord $record
                break
            }
            if (-not $Rest -and $null -ne $status -and
                ($status -lt 200 -or $status -ge 600 -or ($status -ge 400 -and -not $AllowHttpErrorResponse))) {
                $result.Failure = "HTTP $([int]$status)."
            }
        }
        catch {
            $result.Failure = Get-PurviewSafeFailureDetail -ErrorRecord $_
        }
        finally {
            Clear-PurviewAuthErrorHistory -Previous $previous
        }
    }.InvokeReturnAsIs()

    if ($result.Failure -or $null -eq $result.Response) {
        throw "Authentication web request failed. $($result.Failure)".TrimEnd()
    }
    return $result.Response
}

function Invoke-PurviewRedirectCapturingWebRequest {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$Method,
        [Alias('WebSession')][Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        $Body,
        $Headers,
        [string]$ContentType,
        [string]$UserAgent,
        [int]$MaximumRedirection = 0,
        [switch]$AllowHttpErrorResponse
    )

    $request = @{ Uri = $Uri; Method = $Method; MaximumRedirection = $MaximumRedirection }
    if ($Session) { $request.WebSession = $Session }
    if ($null -ne $Body) { $request.Body = $Body }
    if ($Headers) { $request.Headers = $Headers }
    if ($ContentType) { $request.ContentType = $ContentType }
    if ($UserAgent) { $request.UserAgent = $UserAgent }
    return Invoke-PurviewIsolatedAuthRequest -Request $request -AllowHttpErrorResponse:$AllowHttpErrorResponse
}

function Invoke-PurviewAuthRestMethod {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [string]$Method = 'Get',
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        $Headers,
        $Body,
        [string]$ContentType,
        [int]$TimeoutSec
    )

    $request = @{} + $PSBoundParameters
    if ($TimeoutSec) {
        $request.Remove('TimeoutSec')
        $request.ConnectionTimeoutSeconds = $TimeoutSec
        $request.OperationTimeoutSeconds = $TimeoutSec
    }
    $request.MaximumRedirection = 0
    return Invoke-PurviewIsolatedAuthRequest -Request $request -Rest
}

function Invoke-PurviewEntraPageRequest {
    param(
        [string]$Uri,
        [string]$Method = 'Get',
        [Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        $Body,
        $Headers,
        [string]$UserAgent,
        [switch]$AllowHttpErrorResponse
    )

    $current = Assert-PurviewPasskeyEntraUri $Uri
    for ($hop = 0; $hop -le 10; $hop++) {
        $response = Invoke-PurviewRedirectCapturingWebRequest -Uri $current.AbsoluteUri -Method $Method -Session $Session -Body $Body -Headers $Headers -UserAgent $UserAgent -AllowHttpErrorResponse:$AllowHttpErrorResponse
        if ($response.StatusCode -notin 300..399) { return $response }
        $location = Get-PurviewResponseLocation -Response $response
        $next = $null
        if (-not $location -or -not [uri]::TryCreate($current, $location, [ref]$next)) {
            throw 'Entra returned an invalid redirect.'
        }
        if ($Method -eq 'Post' -and $response.StatusCode -in 307, 308) {
            throw 'Entra refused a POST-preserving redirect.'
        }
        $current = Assert-PurviewPasskeyEntraUri $next.AbsoluteUri
        $Method = 'Get'
        $Body = $null
    }
    throw 'Entra exceeded the sign-in redirect limit.'
}

function New-PurviewEstsAuthenticationResult {
    <#
    .SYNOPSIS
        Creates a normalized ESTS authentication result object.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory result object only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$EstsAuthCookieValue
    )

    [pscustomobject]@{
        EstsAuthCookieValue = $EstsAuthCookieValue
        WebSession          = $WebSession
    }
}

function Resolve-PurviewEstsUrl {
    <#
    .SYNOPSIS
        Resolves a relative ESTS URL into an absolute login.microsoftonline.com URL.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Url
    )

    if ($Url -match '^https?://') {
        return $Url
    }

    return "https://login.microsoftonline.com$Url"
}

function Resolve-PurviewSessionTenantId {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,
        [string]$TenantId
    )

    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        return $TenantId
    }

    if ($WebSession -and -not [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)) {
        return
    }

    if ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        return [string]$script:purviewPortalConnection.TenantId
    }
}

function Resolve-PurviewTenantIdFromUsername {
    <#
    .SYNOPSIS
        Resolves an Entra tenant ID from a username.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Username,

        [string]$UserAgent = (Get-PurviewDefaultUserAgent)
    )

    $headers = @{}
    if (-not [string]::IsNullOrWhiteSpace($UserAgent)) {
        $headers['User-Agent'] = $UserAgent
    }

    $usernameDomain = $null
    $usernameParts = $Username -split '@', 2
    if ($usernameParts.Count -eq 2 -and -not [string]::IsNullOrWhiteSpace($usernameParts[1])) {
        $usernameDomain = $usernameParts[1]
    }

    if (-not $usernameDomain) {
        throw "Could not determine a username domain from '$Username'. Specify -TenantId explicitly."
    }

    $discoveryDomain = $usernameDomain
    $userRealmUri = 'https://login.microsoftonline.com/common/userrealm/?user={0}&api-version=2.1' -f [uri]::EscapeDataString($Username)

    try {
        $userRealm = Invoke-RestMethod -Debug:$false -Uri $userRealmUri -Method Get -Headers $headers -ErrorAction Stop -Verbose:$false
        if ($userRealm -and -not [string]::IsNullOrWhiteSpace($userRealm.DomainName)) {
            $discoveryDomain = [string]$userRealm.DomainName
        }
    }
    catch {
        Write-Verbose "User realm discovery failed for $Username. Falling back to the username domain."
    }

    $oidcDiscoveryUri = 'https://login.microsoftonline.com/{0}/v2.0/.well-known/openid-configuration' -f [uri]::EscapeDataString($discoveryDomain)

    try {
        $oidcConfig = Invoke-RestMethod -Debug:$false -Uri $oidcDiscoveryUri -Method Get -Headers $headers -ErrorAction Stop -Verbose:$false
    }
    catch {
        throw "Could not resolve tenant ID for '$Username' using OpenID discovery for domain '$discoveryDomain'. Specify -TenantId explicitly."
    }

    foreach ($value in @($oidcConfig.issuer, $oidcConfig.authorization_endpoint, $oidcConfig.token_endpoint)) {
        if (-not [string]::IsNullOrWhiteSpace($value) -and $value -match 'https://login\.microsoftonline\.com/([0-9a-fA-F-]{36})(?:/|$)') {
            return $Matches[1]
        }
    }

    throw "OpenID discovery for '$discoveryDomain' did not expose a GUID tenant ID. Specify -TenantId explicitly."
}

function Update-PurviewAccessTokenCacheFingerprint {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory access token cache fingerprint for the current PowerShell session')]
    param()

    $fingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
    if ($null -eq $script:purviewAccessTokenCache -or $fingerprint -cne $script:purviewAccessTokenCacheFingerprint) {
        # Replacing the cache also prevents in-flight requests from refilling it after a rotation.
        $script:purviewAccessTokenCache = @{}
        $script:purviewAccessTokenCacheFingerprint = $fingerprint
    }
}
