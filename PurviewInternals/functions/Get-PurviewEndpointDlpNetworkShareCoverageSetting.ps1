function Get-PurviewEndpointDlpNetworkShareCoverageSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled     = $endpointSettings.NetworkPathEnforcementEnabled
        Description = if ($endpointSettings.NetworkPathEnforcementEnabled) {
            'Endpoint DLP coverage for network shares and mapped network drives is enabled.'
        }
        else {
            'Endpoint DLP coverage for network shares and mapped network drives is disabled.'
        }
        RawSetting  = @($endpointSettings.SettingsByName['NetworkPathEnforcementEnabled'])[0]
    }
}
