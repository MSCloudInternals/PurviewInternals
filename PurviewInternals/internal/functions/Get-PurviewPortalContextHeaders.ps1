function Get-PurviewPortalContextHeaders {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'ContextHeaders is a fixed internal helper name used throughout the module')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [ValidateSet('Portal', 'Proxy')]
        [string]$Mode = 'Portal',

        [string]$TenantId,

        [string]$ClientVersion,

        [string]$ClientPage = '/',

        [ValidateSet('visible', 'hidden')]
        [string]$TabVisibility = 'visible',

        [string]$RequestId = ([guid]::NewGuid().ToString()),

        [switch]$SkipConnectionContext
    )

    $resolvedClientVersion = if (-not [string]::IsNullOrWhiteSpace($ClientVersion)) {
        $ClientVersion
    }
    elseif (-not $SkipConnectionContext -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['ClientVersion']) {
        [string]$script:purviewPortalConnection.ClientVersion
    }
    else {
        '1.0.2774.1'
    }

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif (-not $SkipConnectionContext -and $script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    $headers = @{
        Accept              = 'application/json, text/plain, */*'
        Referer             = 'https://purview.microsoft.com/'
        'x-clientpage'      = $ClientPage
        'client-version'    = $resolvedClientVersion
        'x-tabvisible'      = $TabVisibility
        'client-request-id' = $RequestId
    }

    if ($Mode -eq 'Proxy') {
        $headers['client-type'] = 'purview'
        $headers['x-clientpkgversion'] = ''
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $headers['tenantid'] = $resolvedTenantId
        $headers['x-tid'] = $resolvedTenantId
    }

    return $headers
}
