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
        $graphToken = ConvertTo-SecureString -String $response.Token -AsPlainText -Force
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        return $evidence
    }

    $graphRequest = @{
        Authentication = 'Bearer'
        Token = $graphToken
        MaximumRedirection = 0
        TimeoutSec = 20
        Debug = $false
        Verbose = $false
        ErrorAction = 'Stop'
    }
    try {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        if ($modulePrincipal -ne [guid]::Empty) {
            try {
                $user = Invoke-RestMethod -Uri 'https://graph.microsoft.com/v1.0/me?$select=id' @graphRequest
                $graphPrincipal = [guid]::Empty
                if ([guid]::TryParse([string]$user.id, [ref]$graphPrincipal) -and $graphPrincipal -ne [guid]::Empty) {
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
                $organizations = Invoke-RestMethod -Uri 'https://graph.microsoft.com/v1.0/organization?$select=id' @graphRequest
                $organizationId = [guid]::Empty
                if ($organizations.value -is [array] -and $organizations.value.Count -eq 1 -and
                    [guid]::TryParse([string]$organizations.value[0].id, [ref]$organizationId) -and $organizationId -ne [guid]::Empty) {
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
