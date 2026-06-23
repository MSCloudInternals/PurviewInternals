function Get-PurviewDeviceHealthPageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/reportdeviceshealth' -ClientPage 'reportdeviceshealth@mip' -ClientPackageVersion '1.1.722.14' -WebSession $WebSession
}
