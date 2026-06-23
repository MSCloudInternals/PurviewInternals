function Get-PurviewEndpointDlpAdvancedClassificationSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled                 = $endpointSettings.AdvancedClassificationEnabled
        BandwidthLimitEnabled   = $endpointSettings.BandwidthLimitEnabled
        DailyBandwidthLimitInMb = $endpointSettings.DailyBandwidthLimitInMb
        Description             = if ($endpointSettings.AdvancedClassificationEnabled) {
            'Advanced classification scanning and protection is enabled for endpoint DLP.'
        }
        else {
            'Advanced classification scanning and protection is disabled for endpoint DLP.'
        }
        RawSettings             = [pscustomobject][ordered]@{
            AdvancedClassificationEnabled = @($endpointSettings.SettingsByName['AdvancedClassificationEnabled'])[0]
            BandwidthLimitEnabled         = @($endpointSettings.SettingsByName['BandwidthLimitEnabled'])[0]
            DailyBandwidthLimitInMb       = @($endpointSettings.SettingsByName['DailyBandwidthLimitInMB'])[0]
        }
    }
}
