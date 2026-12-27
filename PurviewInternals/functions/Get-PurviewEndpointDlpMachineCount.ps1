function Get-PurviewEndpointDlpMachineCount {
    <#
    .SYNOPSIS
    Gets Endpoint DLP machine count from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpMachineCount

    Returns the current Endpoint DLP machine count for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpMachineCount' -TenantId $TenantId
}
