function Get-PurviewDsiPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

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

    $refererPath = '/dsi/overviewpage'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/dsi/overviewpage?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    return Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'dsiOverview@dsi' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
