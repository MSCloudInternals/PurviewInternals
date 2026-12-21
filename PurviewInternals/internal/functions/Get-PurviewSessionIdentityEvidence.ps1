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
