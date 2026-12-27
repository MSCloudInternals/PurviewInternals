function Get-PurviewEndpointDlpLogCollectionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP log collection settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpLogCollectionSetting

    Checks the current diagnostic log collection configuration.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetEndpointDlpLogCollectionSetting' -TenantId $TenantId
}
