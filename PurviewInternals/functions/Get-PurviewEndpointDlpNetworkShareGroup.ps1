function Get-PurviewEndpointDlpNetworkShareGroup {
    <#
    .SYNOPSIS
    Reads Endpoint DLP network share groups from PolicyConfig.

    .EXAMPLE
    Get-PurviewEndpointDlpNetworkShareGroup -Name 'Finance'

    Returns groups with the literal name Finance. Throws if the inventory cannot be verified.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrWhiteSpace()]
        [string]$Name,

        [ValidateNotNullOrWhiteSpace()]
        [ValidateScript({ [guid]$_ -ne [guid]::Empty })]
        [string]$Id,

        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -RequireHttp200
    $verifiedGroups = Read-PurviewNetworkShareGroupInventory -Response $state.Response -Record $state.Record
    if ($null -eq $verifiedGroups) {
        throw 'Purview PolicyConfig did not return a verifiable network share group inventory.'
    }
    return ConvertTo-PurviewEndpointDlpNetworkShareGroup -State $state -NetworkShareGroups $verifiedGroups -Name $Name -Id $Id
}
