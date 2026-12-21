function Get-PurviewEndpointDlpSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -AllowSingletonEndpointDlpSettings
    return ConvertTo-PurviewEndpointDlpSetting -State $state
}
