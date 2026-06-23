function Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled                    = $endpointSettings.TraceEventMonitoringEnabled
        RetentionDays              = $endpointSettings.TraceFileRetentionInDays
        MaximumStoragePerDeviceInMb = $endpointSettings.TraceFolderSizeLimitInMb
        Description                = if ($endpointSettings.TraceEventMonitoringEnabled) {
            'Always-on diagnostics is enabled for protected Windows devices.'
        }
        else {
            'Always-on diagnostics is disabled for protected Windows devices.'
        }
        RawSettings                = @(
            @($endpointSettings.SettingsByName['TraceEventMonitoringEnabled'])[0]
            @($endpointSettings.SettingsByName['TraceFileRetentionInDays'])[0]
            @($endpointSettings.SettingsByName['TraceFolderSizeLimitInMB'])[0]
        ) | Where-Object { $null -ne $_ }
    }
}
