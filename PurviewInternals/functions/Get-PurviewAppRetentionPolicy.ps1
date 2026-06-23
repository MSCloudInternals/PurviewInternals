function Get-PurviewAppRetentionPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAppRetentionPolicy' -TenantId $TenantId -AllowUnstable
}
