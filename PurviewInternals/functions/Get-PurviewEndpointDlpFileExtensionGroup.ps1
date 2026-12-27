function Get-PurviewEndpointDlpFileExtensionGroup {
    <#
    .SYNOPSIS
    Gets Endpoint DLP file extension groups from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpFileExtensionGroup -Name 'Spreadsheets'

    Returns matching Endpoint DLP file extension groups for the supplied name.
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
    return ConvertTo-PurviewEndpointDlpFileExtensionGroup -State $state -Name $Name -Id $Id
}
