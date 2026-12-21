function Get-PurviewInsiderRiskCloudAppStatus {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskMcasEnabled' -Headers $headers -TenantId $resolvedTenantId
    $isEnabled = [bool]$response.value

    return [pscustomobject][ordered]@{
        TenantId                         = $resolvedTenantId
        Service                          = 'Microsoft Defender for Cloud Apps'
        IsEnabled                        = $isEnabled
        IsDefenderForCloudAppsEnabled    = $isEnabled
        IsMcasEnabled                    = $isEnabled
        Raw                              = $response
    }
}
