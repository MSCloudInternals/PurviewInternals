function Get-PurviewComplianceManagerTenantFilter {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerTenantFilters' -TenantId $TenantId
}
