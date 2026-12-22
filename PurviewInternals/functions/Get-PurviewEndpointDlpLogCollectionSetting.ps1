function Get-PurviewEndpointDlpLogCollectionSetting {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpLogCollectionSetting' -TenantId $TenantId
}
