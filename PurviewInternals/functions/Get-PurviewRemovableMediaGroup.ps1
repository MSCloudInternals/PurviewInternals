function Get-PurviewRemovableMediaGroup {
    <#
    .SYNOPSIS
    Gets removable media groups from Purview.

    .EXAMPLE
    Get-PurviewRemovableMediaGroup -Name 'Managed storage'

    Returns matching removable media groups for the supplied name.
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
    return ConvertTo-PurviewRemovableMediaGroup -State $state -Name $Name -Id $Id
}
