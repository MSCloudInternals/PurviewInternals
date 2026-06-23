function Get-PurviewDeviceHealth {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewDeviceHealthPageHeader -TenantId $TenantId

    $updatedLast1Day = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceUpdatedCountLast1Day' -Headers $headers -TenantId $TenantId
    $last1Day = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceCountLast1Day' -Headers $headers -TenantId $TenantId
    $last3Day = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceCountLast3Day' -Headers $headers -TenantId $TenantId
    $last7Day = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceCountLast7Day' -Headers $headers -TenantId $TenantId
    $last30Day = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceCountLast30Day' -Headers $headers -TenantId $TenantId

    return [pscustomobject][ordered]@{
        UpdatedLast1DayCount = [int]$updatedLast1Day.Count
        Last1DayCount        = [int]$last1Day.Count
        Last3DayCount        = [int]$last3Day.Count
        Last7DayCount        = [int]$last7Day.Count
        Last30DayCount       = [int]$last30Day.Count
        Raw                  = [pscustomobject]@{
            UpdatedLast1Day = $updatedLast1Day
            Last1Day        = $last1Day
            Last3Day        = $last3Day
            Last7Day        = $last7Day
            Last30Day       = $last30Day
        }
    }
}
