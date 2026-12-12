function Get-PurviewLicenseUsagePageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    $resolvedTenantId = Resolve-PurviewSessionTenantId -WebSession $WebSession -TenantId $TenantId

    $refererPath = '/payAsYouGo/cbill/LicenseUsage'
    if (-not [string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        $refererPath = '/payAsYouGo/cbill/LicenseUsage?tid={0}' -f [uri]::EscapeDataString($resolvedTenantId)
    }

    return Get-PurviewPortalRequestHeader -TenantId $resolvedTenantId -RefererPath $refererPath -ClientPage 'licenseUsage@cbill' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
