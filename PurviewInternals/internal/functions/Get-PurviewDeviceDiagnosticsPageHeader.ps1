function Get-PurviewDeviceDiagnosticsPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $WebSession -TenantId $TenantId

    $refererPath = '/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '{0}&tid={1}' -f $refererPath, [uri]::EscapeDataString($resolvedTenantId)
    }

    return Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
