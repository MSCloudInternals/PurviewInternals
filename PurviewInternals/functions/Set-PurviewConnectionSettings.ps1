function Set-PurviewConnectionSettings {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ConnectionSettings is singular by design')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(ParameterSetName = 'Manual')]
        $Xsrf,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$AuthSource = 'PortalCookies',

        [string]$AuthFlow,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [switch]$SkipValidation
    )

    $settings = @{
        TenantId           = $TenantId
        ClientVersion      = $ClientVersion
        UserAgent          = $UserAgent
        AuthSource         = $AuthSource
        AuthFlow           = $AuthFlow
        BrowserPath        = $BrowserPath
        BrowserProfilePath = $BrowserProfilePath
        SkipValidation     = $SkipValidation
    }
    if ($PSCmdlet.ParameterSetName -eq 'WebSession') {
        $settings.WebSession = $WebSession
    }
    else {
        $settings.SccAuth = $SccAuth
        if ($PSBoundParameters.ContainsKey('Xsrf')) {
            $settings.Xsrf = $Xsrf
        }
    }

    $connection = Set-PurviewConnectionSettingsCore @settings
    return Copy-PurviewJsonValue -Value $connection
}

function Set-PurviewConnectionSettingsCore {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

        [Parameter(ParameterSetName = 'Manual')]
        $Xsrf,

        [Parameter(Mandatory, ParameterSetName = 'WebSession')]
        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession,

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$UserAgent,

        [string]$AuthSource = 'PortalCookies',

        [string]$AuthFlow,

        [string]$BrowserPath,

        [string]$BrowserProfilePath,

        [switch]$SkipValidation,

        [Parameter(Mandatory, ParameterSetName = 'ResetWebSession')]
        [switch]$ResetWebSession,

        [hashtable]$ConnectionGuard,

        [switch]$VerifySsoTenant,

        [hashtable]$FailureContext
    )

    function Stop-PurviewCookieInput {
        param([string]$Message)

        if ($FailureContext) { $FailureContext.InputError = $Message }
        throw $Message
    }

    function ConvertTo-PlainTextValue {
        param(
            $Value
        )

        if ($Value -is [System.Security.SecureString]) {
            $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)
            try {
                return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
            }
            finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
            }
        }

        return [string]$Value
    }

    function Test-PurviewPortalCookieValue {
        param([string]$Value, [switch]$XsrfHeader)

        # CookieContainer errors can quote the input. Check cookie octets first.
        if ([string]::IsNullOrWhiteSpace($Value) -or $Value.Length -gt [Net.CookieContainer]::DefaultCookieLengthLimit -or
            $Value -cmatch '[^\x21\x23-\x2B\x2D-\x3A\x3C-\x5B\x5D-\x7E]') {
            return $false
        }
        return -not ($XsrfHeader -and [uri]::UnescapeDataString($Value) -match '[\x00-\x1f\x7f]')
    }

    function Copy-PurviewPortalAuthCookie {
        param([Microsoft.PowerShell.Commands.WebRequestSession]$Session)

        # Never canonicalize a fallback cookie into the source session.
        $jar = [Net.CookieContainer]::new()
        foreach ($name in 'sccauth', 'XSRF-TOKEN') {
            $cookie = Find-PurviewSessionCookie -WebSession $Session -Name $name
            if (-not $cookie -or $cookie.Domain -notin 'purview.microsoft.com', '.purview.microsoft.com' -or
                $cookie.Path -ne '/' -or $cookie.Port -or
                -not (Test-PurviewPortalCookieValue -Value $cookie.Value -XsrfHeader:($name -eq 'XSRF-TOKEN'))) {
                Stop-PurviewCookieInput "Reset requires a valid Purview root $name cookie. Reconnect with Connect-PurviewPortal."
            }
            $copy = [Net.Cookie]::new($name, $cookie.Value, '/')
            $copy.HttpOnly = $cookie.HttpOnly
            $copy.Secure = $cookie.Secure
            $copy.Expires = $cookie.Expires
            $jar.Add([uri]'https://purview.microsoft.com/', $copy)
        }
        # A more specific path can override the root sign-in on broker or proxy requests.
        if (-not (Get-PurviewTenantDiscoveryCookieFingerprint -WebSession $Session)) {
            Stop-PurviewCookieInput 'Reset requires an unambiguous Purview sign-in. Reconnect with Connect-PurviewPortal.'
        }
        return $jar
    }

    function Initialize-PurviewPortalCookieState {
        param(
            [Microsoft.PowerShell.Commands.WebRequestSession]$Session,

            [hashtable]$ConnectionGuard
        )

        if (-not $Session) {
            return
        }

        $xsrfCookie = Find-PurviewSessionCookie -WebSession $Session -Name 'XSRF-TOKEN' -EnsurePurviewHost
        if ($xsrfCookie -and -not [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
            return
        }

        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        try {
            Invoke-PurviewCookiePrimingRequest -WebSession $Session
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
            Write-Verbose 'Purview portal session priming did not complete.'
        }
    }

    if (-not $ConnectionGuard) {
        $ConnectionGuard = @{
            Epoch = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
        }
    }
    $explicitCookies = $ResetWebSession
    if ($PSCmdlet.ParameterSetName -eq 'ResetWebSession') {
        $ErrorActionPreference = 'Stop'
        if (-not $ResetWebSession) { Stop-PurviewCookieInput 'Specify -ResetWebSession to reset the portal session.' }
        $active = $script:purviewPortalSession
        $current = $script:purviewPortalConnection
        if (-not $active -or -not $current) {
            Stop-PurviewCookieInput 'Not connected to the Purview portal. Run Connect-PurviewPortal first.'
        }
        $TenantId = $current.TenantId
        $ClientVersion = $current.ClientVersion
        $UserAgent = (Get-PurviewSessionDefault -WebSession $active).UserAgent
        $AuthSource = 'WebSession'
        $AuthFlow = 'ResetWebSession'
    }
    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }
    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) { $ClientVersion } else { '1.0.2774.1' }
    $resolvedClientPackageVersion = '1.1.722.14'
    $resolvedSession = $null
    $reusePreparedSession = $false

    if ($ResetWebSession) {
        if ($current.ClientPackageVersion) { $resolvedClientPackageVersion = $current.ClientPackageVersion }
        $resolvedSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        $resolvedSession.Cookies = Copy-PurviewPortalAuthCookie -Session $active
    }
    elseif ($PSCmdlet.ParameterSetName -eq 'WebSession') {
        $activeSession = $script:purviewPortalSession
        if ($null -ne $activeSession -and (
                [object]::ReferenceEquals($WebSession, $activeSession) -or
                ($null -ne $WebSession.Cookies -and [object]::ReferenceEquals($WebSession.Cookies, $activeSession.Cookies))
            )) {
            # Preserve local-only reconnect when both canonical portal cookies are already available.
            if ($SkipValidation -and $WebSession.Cookies) {
                $portalCookies = $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')
                $candidatePortalCookie = $portalCookies['sccauth']
                $candidateXsrfCookie = $portalCookies['XSRF-TOKEN']
                $reusePreparedSession = (
                    $null -ne $candidatePortalCookie -and $null -ne $candidateXsrfCookie -and
                    $candidatePortalCookie.Domain -match '(^|\.)purview\.microsoft\.com$' -and $candidatePortalCookie.Path -eq '/' -and
                    $candidateXsrfCookie.Domain -match '(^|\.)purview\.microsoft\.com$' -and $candidateXsrfCookie.Path -eq '/' -and
                    -not [string]::IsNullOrWhiteSpace($candidatePortalCookie.Value) -and
                    -not [string]::IsNullOrWhiteSpace($candidateXsrfCookie.Value)
                )
            }

            if (-not $reusePreparedSession) {
                $ErrorActionPreference = 'Stop'
                throw [System.Management.Automation.ErrorRecord]::new(
                    [InvalidOperationException]::new('The supplied web session shares state with the active Purview connection and requires priming or validation. Supply a session with its own cookie container or disconnect before reconnecting with this session.'),
                    'PurviewReconnectSessionAliased', 'InvalidOperation', $null
                )
            }
        }

        $resolvedSession = $WebSession
    }
    else {
        $resolvedSccAuth = ConvertTo-PlainTextValue -Value $SccAuth
        if ([string]::IsNullOrWhiteSpace($resolvedSccAuth)) {
            throw 'The supplied sccauth value is empty.'
        }

        $resolvedSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $resolvedSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', $resolvedSccAuth, '/', 'purview.microsoft.com')))

        if ($PSBoundParameters.ContainsKey('Xsrf') -and $null -ne $Xsrf) {
            $resolvedXsrf = ConvertTo-PlainTextValue -Value $Xsrf
            if ([string]::IsNullOrWhiteSpace($resolvedXsrf)) {
                throw 'The supplied XSRF value is empty.'
            }
            if (-not (Test-PurviewPortalCookieValue -Value $resolvedXsrf -XsrfHeader)) {
                throw 'The supplied XSRF value is invalid.'
            }
            $resolvedSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', $resolvedXsrf, '/', 'purview.microsoft.com')))
            $explicitCookies = $true
        }
    }

    # PowerShell merges request headers into WebRequestSession.Headers. Detach first
    # because even an independent session can share the active header dictionary.
    $originalSessionHeaders = $resolvedSession.Headers
    $originalSessionUserAgent = $resolvedSession.UserAgent
    $defaults = Get-PurviewSessionDefault -WebSession $resolvedSession
    $candidateSessionHeaders = Copy-PurviewSessionHeader -Defaults $defaults -Overrides @{ tenantid = $null; 'x-tid' = $null }
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $candidateSessionHeaders['tenantid'] = $TenantId
        $candidateSessionHeaders['x-tid'] = $TenantId
    }

    $connectionCommitted = $false
    $validationStage = $null

    try {
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if (-not $reusePreparedSession) {
            $resolvedSession.Headers = $candidateSessionHeaders
            $resolvedSession.UserAgent = $resolvedUserAgent
            Initialize-PurviewPortalCookieState -Session $resolvedSession -ConnectionGuard $connectionGuard
            Assert-PurviewConnectionNotDisconnected @connectionGuard

            $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
            if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
                throw 'The web session is missing the required purview.microsoft.com sccauth cookie.'
            }
        }

        $validationResults = [System.Collections.Generic.List[object]]::new()
        $resolvedTenantId = $TenantId
        $resolvedUsername = $null

        if (-not $SkipValidation) {
            $validationRequest = @{
                WebSession = $resolvedSession
                ConnectionGuard = $connectionGuard
                ValidationHeaders = @{
                    'client-version'    = $resolvedClientVersion
                    'x-clientpkgversion' = $resolvedClientPackageVersion
                }
                SkipConnectionRefresh = $true
                ConnectionTimeoutSeconds = 20
                OperationTimeoutSeconds = 20
                Debug = $false
                Verbose = $false
            }
            if ($TenantId) {
                $validationRequest.ValidationHeaders['tenantid'] = $TenantId
                $validationRequest.ValidationHeaders['x-tid'] = $TenantId
            }
            $validationStage = 'CachedRoles'
            $cachedRolesResponse = Invoke-PurviewPortalRequest -Path '/api/v2/auth/GetCachedRoles?refreshCache=false' -RawResponse @validationRequest
            if (($explicitCookies -or $VerifySsoTenant) -and [int]$cachedRolesResponse.StatusCode -notin 200..299) { throw 'Unexpected validation status.' }
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetCachedRoles'
                    Path       = '/api/v2/auth/GetCachedRoles?refreshCache=false'
                    StatusCode = [int]$cachedRolesResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = 'SpaAuthCode'
            $spaAuthCodeResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode' -RawResponse @validationRequest
            if (($explicitCookies -or $VerifySsoTenant) -and [int]$spaAuthCodeResponse.StatusCode -notin 200..299) { throw 'Unexpected validation status.' }
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetSpaAuthCode'
                    Path       = '/api/Auth/getSpaAuthCode'
                    StatusCode = [int]$spaAuthCodeResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = $null
            if ($VerifySsoTenant) {
                $validationStage = 'ResourceTenant'
                $validationRequest.RequireJsonObject = $true
                $candidateFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession
                if (-not $candidateFingerprint) { throw 'Missing candidate identity.' }
                Assert-PurviewConnectionNotDisconnected @connectionGuard
            }
            try {
                $tokenResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F' @validationRequest
                if ($VerifySsoTenant) {
                    Assert-PurviewConnectionNotDisconnected @connectionGuard
                    if ($candidateFingerprint -cne (Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession)) {
                        throw 'Candidate identity changed during token acquisition.'
                    }
                    $token = $tokenResponse.Token
                    if ($tokenResponse -is [array] -or $token -isnot [string] -or [string]::IsNullOrWhiteSpace($token)) {
                        throw 'Missing broker evidence.'
                    }
                    $graphToken = [Net.NetworkCredential]::new('', $token).SecurePassword
                    try {
                        $organizationId = Get-PurviewGraphIdentityId -Resource organization -GraphToken $graphToken -ConnectionGuard $connectionGuard
                    }
                    finally { $graphToken.Dispose() }
                    if (-not $organizationId -or ($TenantId -and $organizationId -ne [guid]$TenantId)) {
                        throw 'Resource tenant could not be confirmed.'
                    }
                    $resolvedTenantId = [string]$organizationId
                    # Graph proved the tenant. Decoding an opaque token for user metadata remains optional.
                    $validationStage = $null
                }
                if ($tokenResponse -and $tokenResponse.Token) {
                    $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $tokenResponse.Token
                    if (-not $resolvedTenantId) {
                        $resolvedTenantId = $tokenMetadata.TenantId
                    }
                    if (-not $resolvedUsername) {
                        $resolvedUsername = $tokenMetadata.Username
                    }
                }

                $validationResults.Add([pscustomobject]@{
                        Name       = 'GetToken'
                        Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
                        StatusCode = 200
                    }) | Out-Null
            }
            catch {
                Assert-PurviewConnectionNotDisconnected @connectionGuard
                if ($validationStage) { throw }
                $validationResults.Add([pscustomobject]@{
                        Name       = 'GetToken'
                        Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
                        StatusCode = $null
                        Error      = 'The optional portal metadata probe did not complete.'
                    }) | Out-Null
            }
        }

        if ($ResetWebSession) {
            $validationStage = 'PortalCookies'
            # Validation can rotate or expire cookies and set unrelated ones.
            $resolvedSession.Cookies = Copy-PurviewPortalAuthCookie -Session $resolvedSession
            $validationStage = $null
        }
        $connection = [pscustomobject]@{
            PortalHost                 = 'purview.microsoft.com'
            TenantId                   = $resolvedTenantId
            Username                   = $resolvedUsername
            ClientVersion              = $resolvedClientVersion
            ClientPackageVersion       = $resolvedClientPackageVersion
            Source                     = $AuthSource
            AuthFlow                   = if (-not [string]::IsNullOrWhiteSpace($AuthFlow)) { $AuthFlow } else { $AuthSource }
            ConnectedAt                = Get-Date
            RefreshedAt                = Get-Date
            Validated                  = (-not $SkipValidation)
            SupportsProxyTenantInjection = (-not [string]::IsNullOrWhiteSpace($resolvedTenantId))
            BrowserPath                = $BrowserPath
            BrowserProfilePath         = $BrowserProfilePath
            HasRetainedBrowserProfile  = $false
            Validation                 = [object[]]$validationResults.ToArray()
        }
        $connection.PSObject.TypeNames.Insert(0, 'PurviewPortal.Connection')
        Assert-PurviewConnectionNotDisconnected @connectionGuard

        if ($reusePreparedSession) {
            $resolvedSession.Headers = $candidateSessionHeaders
            $resolvedSession.UserAgent = $resolvedUserAgent
        }
        $portalHeaders = @{ 'client-version' = $resolvedClientVersion }
        if ($resolvedTenantId) {
            $portalHeaders['tenantid'] = $resolvedTenantId
            $portalHeaders['x-tid'] = $resolvedTenantId
        }
        $nextRevision = [object]::new()
        $identity = $null
        if ($VerifySsoTenant -and -not $SkipValidation) {
            $identity = @{
                Connection = $connection
                Session = $resolvedSession
                Revision = $nextRevision
                RefreshedAt = $connection.RefreshedAt
                TenantId = $resolvedTenantId
                CookieFingerprint = $candidateFingerprint
                AccountVerification = 'Unknown'
                ResourceTenantVerification = 'Verified'
            }
        }
        # Registration can fail or change the candidate. Check identity after it
        # returns, then check ownership immediately before publishing.
        Register-PurviewActiveSessionHeader -Active $resolvedSession
        if ($identity) {
            $validationStage = 'ResourceTenant'
            if ($candidateFingerprint -cne (Get-PurviewIdentityCookieFingerprint -WebSession $resolvedSession)) {
                throw 'Candidate identity changed.'
            }
            $validationStage = $null
        }
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $script:purviewPortalSession = $resolvedSession
        $script:purviewPortalHeaders = $portalHeaders
        $script:purviewRetainedBrowserProfile = $null
        $script:purviewPortalConnection = $connection
        $script:purviewConnectionIdentity = $identity
        $script:purviewAccessTokenCache = @{}
        $script:purviewAccessTokenCacheFingerprint = $null
        if ($ResetWebSession) { $script:purviewTenantDiscoveryRetry = $null }
        $script:purviewConnectionRevision = $nextRevision
        $connectionCommitted = $true
        return $connection
    }
    catch {
        try {
            Assert-PurviewConnectionNotDisconnected @connectionGuard
        }
        catch {
            $ErrorActionPreference = 'Stop'
            throw $_
        }
        if ($validationStage) {
            if ($FailureContext) { $FailureContext.ValidationStage = $validationStage }
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new("Purview connection validation failed at $validationStage. Reconnect and try again."),
                'PurviewConnectionValidationFailed', 'ConnectionError', $null
            )
        }
        throw
    }
    finally {
        if (-not $connectionCommitted -and [object]::ReferenceEquals($resolvedSession.Headers, $candidateSessionHeaders)) {
            $resolvedSession.Headers = $originalSessionHeaders
            # PowerShell coerces a plain $null to an empty string on assignment.
            $resolvedSession.UserAgent = $originalSessionUserAgent ?? [NullString]::Value
        }
    }
}
