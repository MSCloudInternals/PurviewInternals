function Get-PurviewDeviceFilter {
    <#
    .SYNOPSIS
    Gets device filters from Purview.

    .EXAMPLE
    Get-PurviewDeviceFilter -LookingBackInDays 30 | Select-Object -ExpandProperty OsPlatforms

    Lists operating system filters available for the last 30 days.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]$LookingBackInDays = 30,

        [string]$TenantId
    )

    $route = Get-PurviewRegisteredRoute -Name 'GetPurviewDeviceFilter'
    $headers = Get-PurviewPageHeader -Page 'Device' -TenantId $TenantId
    $response = Invoke-PurviewProxyRequest -Path ('{0}?lookingBackInDays={1}' -f ([string]$route.path), $LookingBackInDays) -Method ([string]$route.method) -Headers $headers -TenantId $TenantId

    return [pscustomobject][ordered]@{
        LookingBackInDays     = $LookingBackInDays
        OsPlatforms           = @($response.OsPlatforms)
        OsVersions            = @($response.OsVersions)
        ConfigurationStatuses = @($response.ConfigStatuses)
        PolicyStatuses        = @($response.PolicyStatuses)
        ValidUserStatus       = $response.ValidUserStatus
        Raw                   = $response
    }
}
