function Get-PurviewEndpointDlpSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpSetting

    Returns the current Endpoint DLP setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -AllowSingletonEndpointDlpSettings
    return ConvertTo-PurviewEndpointDlpSetting -State $state
}
