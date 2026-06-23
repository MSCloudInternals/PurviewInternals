function Get-PurviewDevicePageHeader {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string]$TenantId,

        [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession
    )

    return Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/devices' -ClientPage 'Devices@wicd-cloud' -ClientPackageVersion '20260515.1' -WebSession $WebSession
}
