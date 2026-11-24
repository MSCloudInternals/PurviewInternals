function Set-PurviewConnectionSettings {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ConnectionSettings is singular by design')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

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
    }

    Set-PurviewConnectionSettingsCore @settings
}

function Set-PurviewConnectionSettingsCore {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding(DefaultParameterSetName = 'Manual')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Manual')]
        $SccAuth,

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

        [hashtable]$ConnectionGuard
    )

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
            $null = Invoke-WebRequest -Uri 'https://purview.microsoft.com/' -Method Get -WebSession $Session -Headers @{ Referer = 'https://purview.microsoft.com/' } -Debug:$false -Verbose:$false -ErrorAction Stop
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
    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }
    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) { $ClientVersion } else { '1.0.2774.1' }
    $resolvedClientPackageVersion = '1.1.722.14'
    $resolvedSession = $null
    $reusePreparedSession = $false

    if ($PSCmdlet.ParameterSetName -eq 'WebSession') {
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
    }

    # PowerShell merges request headers into WebRequestSession.Headers. Detach first
    # because even an independent session can share the active header dictionary.
    $originalSessionHeaders = $resolvedSession.Headers
    $headerComparer = if ($null -ne $originalSessionHeaders) {
        $originalSessionHeaders.Comparer
    }
    else {
        [StringComparer]::OrdinalIgnoreCase
    }
    $candidateSessionHeaders = [System.Collections.Generic.Dictionary[string,string]]::new($headerComparer)
    if ($null -ne $originalSessionHeaders) {
        foreach ($header in $originalSessionHeaders.GetEnumerator()) {
            if ($header.Key -notin @('tenantid', 'x-tid')) {
                $candidateSessionHeaders[$header.Key] = $header.Value
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $candidateSessionHeaders['tenantid'] = $TenantId
        $candidateSessionHeaders['x-tid'] = $TenantId
    }

    $connectionStaged = $false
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

        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $previousSession = $script:purviewPortalSession
        $previousHeaders = $script:purviewPortalHeaders
        $previousConnection = $script:purviewPortalConnection
        $previousRetainedBrowserProfile = $script:purviewRetainedBrowserProfile
        $connectionStaged = $true
        $script:purviewRetainedBrowserProfile = $null
        $script:purviewPortalSession = $resolvedSession
        $script:purviewPortalHeaders = @{}
        if ($TenantId) {
            $script:purviewPortalHeaders['tenantid'] = $TenantId
            $script:purviewPortalHeaders['x-tid'] = $TenantId
        }
        $script:purviewPortalHeaders['client-version'] = $resolvedClientVersion

        $validationResults = [System.Collections.Generic.List[object]]::new()
        $resolvedTenantId = $TenantId
        $resolvedUsername = $null

        if (-not $SkipValidation) {
            $validationRequest = @{
                WebSession = $resolvedSession
                ConnectionGuard = $connectionGuard
                ValidationTenantId = $TenantId
                SkipConnectionRefresh = $true
                Debug = $false
                Verbose = $false
            }
            $validationStage = 'CachedRoles'
            $cachedRolesResponse = Invoke-PurviewPortalRequest -Path '/api/v2/auth/GetCachedRoles?refreshCache=false' -RawResponse @validationRequest
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetCachedRoles'
                    Path       = '/api/v2/auth/GetCachedRoles?refreshCache=false'
                    StatusCode = [int]$cachedRolesResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = 'SpaAuthCode'
            $spaAuthCodeResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode' -RawResponse @validationRequest
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetSpaAuthCode'
                    Path       = '/api/Auth/getSpaAuthCode'
                    StatusCode = [int]$spaAuthCodeResponse.StatusCode
                }) | Out-Null

            Assert-PurviewConnectionNotDisconnected @connectionGuard
            $validationStage = $null
            try {
                $tokenResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F' @validationRequest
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
                $validationResults.Add([pscustomobject]@{
                        Name       = 'GetToken'
                        Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
                        StatusCode = $null
                        Error      = 'The optional portal metadata probe did not complete.'
                    }) | Out-Null
            }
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
        if ($resolvedTenantId) {
            $script:purviewPortalHeaders['tenantid'] = $resolvedTenantId
            $script:purviewPortalHeaders['x-tid'] = $resolvedTenantId
        }
        $script:purviewPortalHeaders['client-version'] = $resolvedClientVersion
        $script:purviewRetainedBrowserProfile = $null
        $script:purviewPortalConnection = $connection
        $script:purviewAccessTokenCache = @{}
        $script:purviewConnectionRevision = [object]::new()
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
        if ($connectionStaged) {
            $script:purviewPortalSession = $previousSession
            $script:purviewPortalHeaders = $previousHeaders
            $script:purviewPortalConnection = $previousConnection
            $script:purviewRetainedBrowserProfile = $previousRetainedBrowserProfile
        }
        if ($validationStage) {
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
        }
    }
}
