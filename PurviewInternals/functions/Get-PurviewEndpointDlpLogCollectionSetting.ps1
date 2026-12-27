function Get-PurviewEndpointDlpLogCollectionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP log collection settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpLogCollectionSetting

    Returns the current Endpoint DLP log collection setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpLogCollectionSetting' -TenantId $TenantId
}
