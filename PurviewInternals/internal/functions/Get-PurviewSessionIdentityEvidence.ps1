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
        AccountVerification = 'Unknown'
        ResourceTenantVerification = 'Unknown'
    }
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
