function Get-PurviewPortalRequestHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [string]$RefererPath = '/',

        [string]$ClientPage = '/',

        [string]$RequestContext = 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1',

        [string]$ClientPackageVersion,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedSession = if ($WebSession) { $WebSession } else { $script:purviewPortalSession }
    if (-not $resolvedSession) {
        $ErrorActionPreference = 'Stop'
        throw 'No Purview portal session is available. Run Connect-PurviewPortal first or provide -WebSession.'
    }

    $usesActiveSession = [object]::ReferenceEquals($resolvedSession, $script:purviewPortalSession)
    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch }
    if ($usesActiveSession) {
        $connectionGuard.ConnectionRevision = $script:purviewConnectionRevision
    }

    if ($usesActiveSession -and -not $WebSession) {
        $refreshRequired = Test-PurviewConnectionRefreshRequired -WebSession $resolvedSession -RequireXsrfCookie
        Assert-PurviewConnectionNotDisconnected @connectionGuard
        if ($refreshRequired) {
            $null = Update-PurviewConnectionSettings
        }
    }

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    $resolvedClientPackageVersion = if (-not [string]::IsNullOrWhiteSpace($ClientPackageVersion)) {
        $ClientPackageVersion
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientPackageVersion']) {
        [string]$script:purviewPortalConnection.ClientPackageVersion
    }
    else {
        '1.1.722.14'
    }

    $xsrfCookie = Find-PurviewSessionCookie -WebSession $resolvedSession -Name 'XSRF-TOKEN' -EnsurePurviewHost
    if (-not $xsrfCookie -or [string]::IsNullOrWhiteSpace([string]$xsrfCookie.Value)) {
        throw 'The Purview portal session does not include the XSRF-TOKEN cookie required for this request.'
    }

    $headers = @{
        Accept               = 'application/json, text/plain, */*'
        Referer              = 'https://purview.microsoft.com{0}' -f $RefererPath
        'x-clientpage'       = $ClientPage
        'x-clientpkgversion' = $resolvedClientPackageVersion
        'x-tabvisible'       = 'visible'
        'request-context'    = $RequestContext
        'request-id'         = '|{0}.{1}' -f ([guid]::NewGuid().ToString('N')), ([guid]::NewGuid().ToString('N'))
        'x-xsrf-token'       = [uri]::UnescapeDataString([string]$xsrfCookie.Value)
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $headers['x-tid'] = $resolvedTenantId
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard
    return $headers
}
