function Get-PurviewInsiderRiskPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskPolicy' -TenantId $TenantId
}
