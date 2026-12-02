function Get-PurviewEndpointDlpSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    return ConvertTo-PurviewEndpointDlpSetting -State $state
}
