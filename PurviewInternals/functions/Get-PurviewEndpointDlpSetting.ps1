function Get-PurviewEndpointDlpSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpSetting

    Gets the combined configuration for comparing several endpoint settings in one read.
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
