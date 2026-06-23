function Get-PurviewRetentionPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetRetentionPolicy' -TenantId $TenantId
}
