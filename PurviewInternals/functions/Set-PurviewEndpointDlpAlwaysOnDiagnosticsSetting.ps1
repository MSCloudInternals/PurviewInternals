function Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [bool]$Enabled,

        [ValidateSet(30, 60, 90)]
        [int]$RetentionDays,

        [ValidateRange(500, 1500)]
        [int]$MaximumStoragePerDeviceInMb,

        [string]$TenantId,

        [switch]$PassThru
    )

    if (
        -not $PSBoundParameters.ContainsKey('Enabled') -and
        -not $PSBoundParameters.ContainsKey('RetentionDays') -and
        -not $PSBoundParameters.ContainsKey('MaximumStoragePerDeviceInMb')
    ) {
        throw 'Specify at least one always-on diagnostics setting to update.'
    }

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $existingSettings = @($state.Record.EndpointDlpGlobalSettingsPsws | ForEach-Object {
            if ($_ -is [string]) {
                ConvertFrom-PurviewJsonValue -Value $_
            }
            else {
                $_
            }
        })

    $currentSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $settingsToApply = [ordered]@{
        TraceEventMonitoringEnabled = if ($PSBoundParameters.ContainsKey('Enabled')) {
            ([string]$Enabled).ToLowerInvariant()
        }
        else {
            ([string][bool]$currentSettings.TraceEventMonitoringEnabled).ToLowerInvariant()
        }
        TraceFileRetentionInDays    = if ($PSBoundParameters.ContainsKey('RetentionDays')) {
            [string]$RetentionDays
        }
        else {
            [string]$currentSettings.TraceFileRetentionInDays
        }
        TraceFolderSizeLimitInMB    = if ($PSBoundParameters.ContainsKey('MaximumStoragePerDeviceInMb')) {
            [string]$MaximumStoragePerDeviceInMb
        }
        else {
            [string]$currentSettings.TraceFolderSizeLimitInMb
        }
    }

    $targetSettingNames = @($settingsToApply.Keys)
    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $seenSettings = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    foreach ($setting in $existingSettings) {
        if (
            $null -eq $setting -or
            -not ($setting.PSObject.Properties.Name -contains 'Setting') -or
            [string]::IsNullOrWhiteSpace([string]$setting.Setting)
        ) {
            $updatedSettings.Add($setting)
            continue
        }

        $settingName = [string]$setting.Setting
        if ($targetSettingNames -contains $settingName) {
            if ($seenSettings.Add($settingName)) {
                $updatedSetting = [ordered]@{}
                foreach ($property in @($setting.PSObject.Properties)) {
                    $updatedSetting[$property.Name] = $property.Value
                }

                $updatedSetting['Setting'] = $settingName
                $updatedSetting['Value'] = $settingsToApply[$settingName]
                $updatedSettings.Add([pscustomobject]$updatedSetting)
            }

            continue
        }

        $updatedSettings.Add($setting)
    }

    foreach ($settingName in $targetSettingNames) {
        if ($seenSettings.Contains($settingName)) {
            continue
        }

        $updatedSettings.Add([pscustomobject][ordered]@{
                Value   = $settingsToApply[$settingName]
                Setting = $settingName
            })
    }

    $currentMatchesDesired =
        ([string][bool]$currentSettings.TraceEventMonitoringEnabled).ToLowerInvariant() -eq $settingsToApply['TraceEventMonitoringEnabled'] -and
        ([string]$currentSettings.TraceFileRetentionInDays) -eq $settingsToApply['TraceFileRetentionInDays'] -and
        ([string]$currentSettings.TraceFolderSizeLimitInMb) -eq $settingsToApply['TraceFolderSizeLimitInMB']

    if ($currentMatchesDesired) {
        if ($PassThru) {
            return Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -TenantId $TenantId
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess('Always-on diagnostics', 'Update Purview endpoint DLP always-on diagnostics settings')) {
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -TenantId $TenantId
    }
}
