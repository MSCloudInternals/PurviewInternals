function Get-PurviewComplianceManagerTenantFilter {
    <#
    .SYNOPSIS
    Gets Compliance Manager tenant filters from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerTenantFilter

    Returns the current Compliance Manager tenant filter for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerTenantFilters' -TenantId $TenantId
}
