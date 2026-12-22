function Get-PurviewTenantContext {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetTenantContext' -TenantId $TenantId
}
