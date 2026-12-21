function Get-PurviewEndpointDlpMachineCount {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpMachineCount' -TenantId $TenantId
}
