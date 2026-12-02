function Get-PurviewEndpointDlpFileExtensionGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    return ConvertTo-PurviewEndpointDlpFileExtensionGroup -State $state -Name $Name -Id $Id
}
