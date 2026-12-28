function Update-PurviewConnectionSettings {
    <#
    .SYNOPSIS
    Refreshes portal connection settings for the current PowerShell session.

    .EXAMPLE
    Update-PurviewConnectionSettings | Out-Null

    Refreshes the current portal connection in memory. If it has expired, connect again.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ConnectionSettings is singular by design')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory session state for the current PowerShell session')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    function Resolve-ClientVersionFromContent {
        param(
            [AllowEmptyString()]
            [string]$Content
        )

        if ([string]::IsNullOrWhiteSpace($Content)) {
            return $null
        }

        foreach ($pattern in @(
            '"client-version"\s*:\s*"(?<value>[^"]+)"',
            '"clientVersion"\s*:\s*"(?<value>[^"]+)"',
            'client-version=(?<quote>["''])(?<value>[^"'']+)\k<quote>',
            'clientVersion=(?<quote>["''])(?<value>[^"'']+)\k<quote>'
        )) {
            $match = [regex]::Match($Content, $pattern)
            if ($match.Success) {
                return $match.Groups['value'].Value
            }
        }

        return $null
    }

    function Resolve-ClientPackageVersionFromContent {
        param(
            [AllowEmptyString()]
            [string]$Content
        )

        if ([string]::IsNullOrWhiteSpace($Content)) {
            return $null
        }

        foreach ($pattern in @(
            'scc-runtime/(?<value>[0-9.]+)/runtime\.js',
            'scc-runtime/(?<value>[0-9.]+)/unifiedShell\.js'
        )) {
            $match = [regex]::Match($Content, $pattern)
            if ($match.Success) {
                return $match.Groups['value'].Value
            }
        }

        return $null
    }

    $connectionGuard = @{
        Epoch = $script:purviewDisconnectEpoch
        ConnectionRevision = $script:purviewConnectionRevision
    }
    $session = $script:purviewPortalSession
    if (-not $session) {
        $ErrorActionPreference = 'Stop'
        throw 'Not connected to the Purview portal. Run Connect-PurviewPortal first.'
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    $portalBaseUri = 'https://purview.microsoft.com/'
    $refreshSession = $null
    $failureMessage = 'Refreshing the Purview portal session failed. Reconnect with Connect-PurviewPortal.'
    try {
        # Stage Set-Cookie updates in a separate jar, including any cookie deletions.
        $activeCookies = $session.Cookies
        $refreshCookies = [Net.CookieContainer]::new(
            $activeCookies.Capacity, $activeCookies.PerDomainCapacity, $activeCookies.MaxCookieSize
        )
        $refreshCookies.Add($activeCookies.GetAllCookies())
        $refreshSession = Copy-PurviewSessionForSingleAttempt -WebSession $session
        $refreshSession.Cookies = $refreshCookies
        $portalCookie = Find-PurviewSessionCookie -WebSession $refreshSession -Name 'sccauth' -EnsurePurviewHost
        if (-not $portalCookie -or [string]::IsNullOrWhiteSpace([string]$portalCookie.Value)) {
            $failureMessage = 'The Purview portal session no longer contains the sccauth cookie. Reconnect with Connect-PurviewPortal.'
            throw $failureMessage
        }

        $homeResponse = Invoke-PurviewSessionWebRequest -Request @{
            Uri = $portalBaseUri
            Method = 'Get'
            WebSession = $refreshSession
            ConnectionTimeoutSeconds = 20
            OperationTimeoutSeconds = 20
            Headers = @{ Referer = $portalBaseUri }
            MaximumRedirection = 0
            MaximumRetryCount = 0
            SkipHttpErrorCheck = $true
            ErrorAction = 'Stop'
            Debug = $false
            Verbose = $false
        } -ExcludeDefaultHeaders 'x-xsrf-token'

        $statusCode = $homeResponse.PSObject.Properties['StatusCode'].Value
        # A successful response can also expire or clear the portal sign-in.
        $portalCookies = $refreshCookies.GetCookies($portalBaseUri)
        $xsrfCookie = $portalCookies['XSRF-TOKEN']
        if (($statusCode -isnot [int] -and $statusCode -isnot [System.Net.HttpStatusCode]) -or
            $statusCode -lt 200 -or $statusCode -ge 300 -or
            [string]::IsNullOrWhiteSpace($portalCookies['sccauth']?.Value) -or
            -not $xsrfCookie -or $xsrfCookie.Value -match '%(?![a-fA-F0-9]{2})') {
            throw 'The Purview home response did not establish a valid session.'
        }
        $xsrfToken = [uri]::UnescapeDataString($xsrfCookie.Value)
        if ([string]::IsNullOrWhiteSpace($xsrfToken) -or $xsrfToken -match '[\x00-\x1f\x7f]') {
            throw 'The Purview home response did not establish a valid session.'
        }
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [InvalidOperationException]::new($failureMessage),
            'PurviewConnectionRefreshFailed', 'ConnectionError', $null
        )
    }
    finally {
        ${refreshSession}?.Dispose()
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    # Publish the validated jar in one operation, keeping cookies for other origins.
    $session.Cookies = $refreshCookies
    $resolvedClientVersion = Resolve-ClientVersionFromContent -Content $homeResponse.Content
    if (-not $resolvedClientVersion -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientVersion']) {
        $resolvedClientVersion = [string]$script:purviewPortalConnection.ClientVersion
    }
    if (-not $resolvedClientVersion) {
        $resolvedClientVersion = '1.0.2774.1'
    }

    $resolvedClientPackageVersion = Resolve-ClientPackageVersionFromContent -Content $homeResponse.Content
    if (-not $resolvedClientPackageVersion -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
        $resolvedClientPackageVersion = [string]$script:purviewPortalConnection.ClientPackageVersion
    }
    if (-not $resolvedClientPackageVersion) {
        $resolvedClientPackageVersion = '1.1.722.14'
    }

    $resolvedTenantId = if ($script:purviewPortalConnection) { [string]$script:purviewPortalConnection.TenantId } else { $null }
    $resolvedUsername = if ($script:purviewPortalConnection) { [string]$script:purviewPortalConnection.Username } else { $null }

    $tenantDiscoveryFingerprint = $null
    if (-not $resolvedTenantId -or -not $resolvedUsername) {
        if ($null -ne $connectionGuard.ConnectionRevision -and [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
            # Bind the attempt to the sign-in that sends discovery, even if the response rotates it.
            $tenantDiscoveryFingerprint = Get-PurviewTenantDiscoveryCookieFingerprint -WebSession $session
        }
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        try {
            $tokenResponse = Invoke-PurviewPortalRequest -Path '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F' -WebSession $session -ConnectionGuard $connectionGuard -SkipConnectionRefresh -ConnectionTimeoutSeconds 20 -OperationTimeoutSeconds 20 -Debug:$false -Verbose:$false
            if ($tokenResponse -and $tokenResponse.Token) {
                $tokenMetadata = Get-PurviewJwtTokenDetail -AccessToken $tokenResponse.Token
                if (-not $resolvedTenantId) {
                    $resolvedTenantId = $tokenMetadata.TenantId
                }
                if (-not $resolvedUsername) {
                    $resolvedUsername = $tokenMetadata.Username
                }
            }
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @connectionGuard
            Write-Verbose 'The optional Purview connection metadata refresh failed.'
        }
    }

    $refreshedAt = Get-Date
    Assert-PurviewConnectionNotDisconnected @connectionGuard
    $script:purviewConnectionIdentity = $null
    $script:purviewPortalHeaders['client-version'] = $resolvedClientVersion
    if ($resolvedTenantId) {
        $script:purviewPortalHeaders['tenantid'] = $resolvedTenantId
        $script:purviewPortalHeaders['x-tid'] = $resolvedTenantId
    }

    if (-not $script:purviewPortalConnection) {
        $script:purviewPortalConnection = [pscustomobject]@{
            PortalHost                    = 'purview.microsoft.com'
            TenantId                      = $resolvedTenantId
            Username                      = $resolvedUsername
            ClientVersion                 = $resolvedClientVersion
            ClientPackageVersion          = $resolvedClientPackageVersion
            Source                        = 'Unknown'
            AuthFlow                      = 'Unknown'
            ConnectedAt                   = $refreshedAt
            RefreshedAt                   = $refreshedAt
            Validated                     = $false
            SupportsProxyTenantInjection  = (-not [string]::IsNullOrWhiteSpace($resolvedTenantId))
            BrowserPath                   = $null
            BrowserProfilePath            = $null
            HasRetainedBrowserProfile     = $false
            Validation                    = @()
        }
        $script:purviewPortalConnection.PSObject.TypeNames.Insert(0, 'PurviewPortal.Connection')
    }
    else {
        $script:purviewPortalConnection.ClientVersion = $resolvedClientVersion
        if ($script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
            $script:purviewPortalConnection.ClientPackageVersion = $resolvedClientPackageVersion
        }
        else {
            $script:purviewPortalConnection.PSObject.Properties.Add([System.Management.Automation.PSNoteProperty]::new('ClientPackageVersion', $resolvedClientPackageVersion))
        }
        $script:purviewPortalConnection.TenantId = $resolvedTenantId
        $script:purviewPortalConnection.Username = $resolvedUsername
        $script:purviewPortalConnection.RefreshedAt = $refreshedAt
        $script:purviewPortalConnection.SupportsProxyTenantInjection = (-not [string]::IsNullOrWhiteSpace($resolvedTenantId))
    }

    # Only defer optional discovery after the required refresh has committed.
    $script:purviewTenantDiscoveryRetry = if ($tenantDiscoveryFingerprint -and
        [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        @{
            ConnectionRevision = $connectionGuard.ConnectionRevision
            CookieFingerprint  = $tenantDiscoveryFingerprint
            AttemptedAtUtc     = $refreshedAt.ToUniversalTime()
        }
    }

    return Copy-PurviewJsonValue -Value $script:purviewPortalConnection
}
