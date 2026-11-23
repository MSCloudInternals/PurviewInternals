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

        [switch]$SkipValidation,

        [string]$ExpectedUsername,

        [guid]$ExpectedTenantId
    )

    $identityParameters = Get-PurviewConnectionIdentityParameters -BoundParameters $PSBoundParameters
    $verifyIdentity = $identityParameters.Count -gt 0
    if ($verifyIdentity -and $WebSession -and [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)) {
        throw 'Use a separate WebSession to verify a new connection while preserving the active session.'
    }

    $DebugPreference = 'SilentlyContinue'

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
            [Microsoft.PowerShell.Commands.WebRequestSession]$Session
        )

        if (-not $Session) {
            return
        }

        $xsrfCookie = Find-PurviewSessionCookie -WebSession $Session -Name 'XSRF-TOKEN' -EnsurePurviewHost
        if ($xsrfCookie -and -not [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
            return
        }

        try {
            $null = Invoke-WebRequest -Uri 'https://purview.microsoft.com/' -Method Get -WebSession $Session -Headers @{ Referer = 'https://purview.microsoft.com/' } -Debug:$false -Verbose:$false -ErrorAction Stop
        }
        catch {
            Write-Verbose 'Purview portal session priming did not complete.'
        }
    }

    $resolvedUserAgent = if (-not [string]::IsNullOrWhiteSpace($UserAgent)) { $UserAgent } else { Get-PurviewDefaultUserAgent }
    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) { $ClientVersion } else { '1.0.2774.1' }
    $resolvedClientPackageVersion = '1.1.722.14'
    $resolvedSession = $null

    if ($PSCmdlet.ParameterSetName -eq 'WebSession') {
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

    $resolvedSession.UserAgent = $resolvedUserAgent
    Initialize-PurviewPortalCookieState -Session $resolvedSession

    $portalCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'sccauth' -EnsurePurviewHost
    if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
        throw 'The web session is missing the required purview.microsoft.com sccauth cookie.'
    }

    $connectionHeaders = @{ 'client-version' = $resolvedClientVersion }
    if ($TenantId) {
        $connectionHeaders['tenantid'] = $TenantId
        $connectionHeaders['x-tid'] = $TenantId
    }

    $validationResults = [System.Collections.Generic.List[object]]::new()
    $resolvedTenantId = $TenantId
    $resolvedUsername = $null
    $authenticatedTenant = $null
    if (-not $SkipValidation) {
        $probeParameters = @{
            WebSession            = $resolvedSession
            Headers               = $connectionHeaders
            SkipConnectionRefresh = $true
            SkipConnectionContext = $true
        }
        $validationStage = 'CachedRoles'
        try {
            $cachedRolesResponse = Invoke-PurviewPortalRequest -Path '/api/v2/auth/GetCachedRoles?refreshCache=false' -RawResponse @probeParameters
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetCachedRoles'
                    Path       = '/api/v2/auth/GetCachedRoles?refreshCache=false'
                    StatusCode = [int]$cachedRolesResponse.StatusCode
                })

            $validationStage = 'SpaAuthCode'
            $spaAuthCodeResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode' -RawResponse @probeParameters
            $validationResults.Add([pscustomobject]@{
                    Name       = 'GetSpaAuthCode'
                    Path       = '/api/Auth/getSpaAuthCode'
                    StatusCode = [int]$spaAuthCodeResponse.StatusCode
                })
        }
        catch {
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new("Purview connection validation failed at $validationStage. Reconnect and try again."),
                'PurviewConnectionValidationFailed', 'ConnectionError', $null
            )
        }

        $identityProbeResult = [ordered]@{
            Name       = 'GetToken'
            Path       = '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
            StatusCode = $null
        }
        try {
            $tokenResponse = Invoke-PurviewPortalRequest -Path $identityProbeResult.Path @probeParameters
            if ($tokenResponse -and $tokenResponse.Token) {
                $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $tokenResponse.Token
                $authenticatedTenant = $tokenMetadata.TenantId
                $resolvedUsername = $tokenMetadata.Username
            }
            $identityProbeResult.StatusCode = 200
        }
        catch {
            $identityProbeResult['Error'] = 'The portal identity probe did not complete.'
        }

        $validationResults.Add([pscustomobject]$identityProbeResult)
    }

    if ($verifyIdentity) {
        $authenticatedTenantId = [guid]::Empty
        if ([string]::IsNullOrWhiteSpace([string]$resolvedUsername) -or
            -not [guid]::TryParse([string]$authenticatedTenant, [ref]$authenticatedTenantId) -or
            $authenticatedTenantId -eq [guid]::Empty) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new('Purview could not verify the signed-in account and tenant. Reconnect and confirm the selected account and tenant.'),
                'PurviewConnectionIdentityUnavailable', 'AuthenticationError', $null
            )
        }
        if (-not [string]::Equals([string]$resolvedUsername, $ExpectedUsername, [StringComparison]::OrdinalIgnoreCase) -or
            $authenticatedTenantId -ne $ExpectedTenantId) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new('The signed-in Purview account or tenant does not match the expected identity. Reconnect with the intended account and tenant.'),
                'PurviewConnectionIdentityMismatch', 'AuthenticationError', $null
            )
        }
        $resolvedTenantId = $authenticatedTenantId.ToString()
    }
    elseif (-not $resolvedTenantId) {
        $resolvedTenantId = $authenticatedTenant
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
        Validation                 = [object[]]$validationResults.ToArray()
    }
    $connection.PSObject.TypeNames.Insert(0, 'PurviewPortal.Connection')

    if ($resolvedTenantId) {
        $connectionHeaders['tenantid'] = $resolvedTenantId
        $connectionHeaders['x-tid'] = $resolvedTenantId
    }
    $script:purviewPortalSession = $resolvedSession
    $script:purviewPortalHeaders = $connectionHeaders
    $script:purviewPortalConnection = $connection
    $script:purviewAccessTokenCache = @{}
    return $connection
}
