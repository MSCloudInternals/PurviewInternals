function Get-PurviewRetentionLabel {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetRetentionLabel' -TenantId $TenantId
}
