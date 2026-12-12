function Get-PurviewAdministrativeUnitPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $WebSession -TenantId $TenantId

    $refererPath = '/settings/administrativeUnit'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/settings/administrativeUnit?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    return Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'administrativeUnit@permission' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
