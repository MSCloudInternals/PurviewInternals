function Get-PurviewRemovableMediaGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    return ConvertTo-PurviewRemovableMediaGroup -State $state -Name $Name -Id $Id
}
