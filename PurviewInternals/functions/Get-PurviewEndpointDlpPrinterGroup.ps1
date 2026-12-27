function Get-PurviewEndpointDlpPrinterGroup {
    <#
    .SYNOPSIS
    Gets Endpoint DLP printer groups from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpPrinterGroup -Name 'Office printers'

    Returns matching Endpoint DLP printer groups for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    return ConvertTo-PurviewEndpointDlpPrinterGroup -State $state -Name $Name -Id $Id
}
