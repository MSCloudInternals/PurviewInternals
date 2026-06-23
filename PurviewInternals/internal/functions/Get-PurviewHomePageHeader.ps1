function Get-PurviewHomePageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [string]$Accept = 'application/json, text/plain, */*',

        [switch]$IncludeAcceptedStatusCode,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    $refererPath = '/home'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/home?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    $headers = Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'home@purview-platformexperience' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
    $headers.Accept = $Accept

    if ($IncludeAcceptedStatusCode) {
        $headers['x-accepted-statuscode'] = '3..|4..|50.'
    }

    return $headers
}
