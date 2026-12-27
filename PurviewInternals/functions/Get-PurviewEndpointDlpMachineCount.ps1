function Get-PurviewEndpointDlpMachineCount {
    <#
    .SYNOPSIS
    Gets Endpoint DLP machine count from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpMachineCount

    Retrieves the endpoint inventory count without listing individual devices.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpMachineCount' -TenantId $TenantId
}
