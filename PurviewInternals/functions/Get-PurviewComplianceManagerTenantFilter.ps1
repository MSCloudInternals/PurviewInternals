function Get-PurviewComplianceManagerTenantFilter {
    <#
    .SYNOPSIS
    Gets Compliance Manager tenant filters from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerTenantFilter

    Lists the filter choices used by Compliance Manager for this tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerTenantFilters' -TenantId $TenantId
}
