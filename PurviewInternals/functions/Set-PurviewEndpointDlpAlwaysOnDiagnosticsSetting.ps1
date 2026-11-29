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

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)


    $updatesCap = $PSBoundParameters.ContainsKey('MaximumStoragePerDeviceInMb')
    $capOnly = $updatesCap -and -not $PSBoundParameters.ContainsKey('Enabled') -and -not $PSBoundParameters.ContainsKey('RetentionDays')
    if ($capOnly) {
        $settingsToApply = [ordered]@{ TraceFolderSizeLimitInMB = [string]$MaximumStoragePerDeviceInMb }
        $capRows = @($existingSettings | Where-Object Setting -eq 'TraceFolderSizeLimitInMB')
        $currentCap = 0
        $currentMatchesDesired = $capRows.Count -eq 1 -and [int]::TryParse([string]$capRows[0].Value, [ref]$currentCap) -and $currentCap -eq $MaximumStoragePerDeviceInMb
    }
    else {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $currentSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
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

        $currentMatchesDesired =
            ([string][bool]$currentSettings.TraceEventMonitoringEnabled).ToLowerInvariant() -eq $settingsToApply['TraceEventMonitoringEnabled'] -and
            ([string]$currentSettings.TraceFileRetentionInDays) -eq $settingsToApply['TraceFileRetentionInDays'] -and
            ([string]$currentSettings.TraceFolderSizeLimitInMb) -eq $settingsToApply['TraceFolderSizeLimitInMB']
    }

    if ($updatesCap) {
        $expectedSettings = @{ TraceFolderSizeLimitInMB = $MaximumStoragePerDeviceInMb }
        if ($PSBoundParameters.ContainsKey('Enabled')) {
            $expectedSettings.TraceEventMonitoringEnabled = $Enabled
        }
        if ($PSBoundParameters.ContainsKey('RetentionDays')) {
            $expectedSettings.TraceFileRetentionInDays = $RetentionDays
        }
        if (-not $capOnly -and $currentMatchesDesired) {
            $currentMatchesDesired = Test-PurviewEndpointDlpScalarReadback -SettingsByName $currentSettings.SettingsByName -Expected $expectedSettings
        }
    }

    $targetSettingNames = @($settingsToApply.Keys)
    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $seenSettings = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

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

    if ($currentMatchesDesired) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess('Always-on diagnostics', 'Update Purview endpoint DLP always-on diagnostics settings')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        if ($updatesCap) {
            $settingName = if ($capOnly) { 'diagnostics storage cap' } else { 'always-on diagnostics settings' }
            $savedSetting = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName $settingName -Read {
                Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                Test-PurviewEndpointDlpScalarReadback -SettingsByName $actual.SettingsByName -Expected $expectedSettings
            }

            if ($PassThru) {
                return ConvertTo-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -EndpointSettings $savedSetting
            }
            return
        }
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
