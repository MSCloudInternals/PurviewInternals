function Set-PurviewEndpointDlpAdvancedClassificationSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [bool]$Enabled,

        [bool]$BandwidthLimitEnabled,

        [ValidateRange(0, 2147483647)]
        [int]$DailyBandwidthLimitInMb,

        [string]$TenantId,

        [switch]$PassThru
    )

    if (-not $PSBoundParameters.ContainsKey('Enabled') -and -not $PSBoundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $PSBoundParameters.ContainsKey('DailyBandwidthLimitInMb')) {
        throw 'Specify at least one advanced classification setting to update.'
    }

    if ($PSBoundParameters.ContainsKey('Enabled') -and -not $Enabled) {
        $BandwidthLimitEnabled = $false
        $DailyBandwidthLimitInMb = 0
    }

    if ($PSBoundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $BandwidthLimitEnabled) {
        $DailyBandwidthLimitInMb = 0
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $updatesCap = $PSBoundParameters.ContainsKey('DailyBandwidthLimitInMb')
    $capOnly = $updatesCap -and -not $PSBoundParameters.ContainsKey('Enabled') -and -not $PSBoundParameters.ContainsKey('BandwidthLimitEnabled')
    if ($capOnly) {
        $settingsToApply = [ordered]@{ DailyBandwidthLimitInMB = [string]$DailyBandwidthLimitInMb }
        $capRows = @($existingSettings | Where-Object Setting -eq 'DailyBandwidthLimitInMB')
        $currentCap = 0
        $currentMatchesDesired = $capRows.Count -eq 1 -and [int]::TryParse([string]$capRows[0].Value, [ref]$currentCap) -and $currentCap -eq $DailyBandwidthLimitInMb
    }
    else {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $currentSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $settingsToApply = [ordered]@{
            AdvancedClassificationEnabled = if ($PSBoundParameters.ContainsKey('Enabled')) {
                ([string]$Enabled).ToLowerInvariant()
            }
            else {
                ([string][bool]$currentSettings.AdvancedClassificationEnabled).ToLowerInvariant()
            }
            BandwidthLimitEnabled         = if ($PSBoundParameters.ContainsKey('BandwidthLimitEnabled')) {
                ([string]$BandwidthLimitEnabled).ToLowerInvariant()
            }
            else {
                ([string][bool]$currentSettings.BandwidthLimitEnabled).ToLowerInvariant()
            }
            DailyBandwidthLimitInMB       = if ($PSBoundParameters.ContainsKey('DailyBandwidthLimitInMb') -or ($PSBoundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $BandwidthLimitEnabled)) {
                [string]$DailyBandwidthLimitInMb
            }
            else {
                [string]$currentSettings.DailyBandwidthLimitInMb
            }
        }

        $currentMatchesDesired =
            ([string][bool]$currentSettings.AdvancedClassificationEnabled).ToLowerInvariant() -eq $settingsToApply['AdvancedClassificationEnabled'] -and
            ([string][bool]$currentSettings.BandwidthLimitEnabled).ToLowerInvariant() -eq $settingsToApply['BandwidthLimitEnabled'] -and
            ([string]$currentSettings.DailyBandwidthLimitInMb) -eq $settingsToApply['DailyBandwidthLimitInMB']
    }

    $targetSettingNames = @($settingsToApply.Keys)
    $updatedSettings = @()
    $seenSettings = @{}

    foreach ($setting in $existingSettings) {
        if ($setting.PSObject.Properties.Name -contains 'Setting' -and $targetSettingNames -contains [string]$setting.Setting) {
            $settingName = [string]$setting.Setting

            if (-not $seenSettings.ContainsKey($settingName)) {
                $updatedSetting = [ordered]@{}
                foreach ($property in @($setting.PSObject.Properties)) {
                    $updatedSetting[$property.Name] = $property.Value
                }

                $updatedSetting['Setting'] = $settingName
                $updatedSetting['Value'] = $settingsToApply[$settingName]
                $updatedSettings += [pscustomobject]$updatedSetting
                $seenSettings[$settingName] = $true
            }

            continue
        }

        $updatedSettings += $setting
    }

    foreach ($settingName in $targetSettingNames) {
        if ($seenSettings.ContainsKey($settingName)) {
            continue
        }

        $updatedSettings += [pscustomobject][ordered]@{
            Value   = $settingsToApply[$settingName]
            Setting = $settingName
        }
    }

    if ($currentMatchesDesired) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpAdvancedClassificationSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess('Advanced classification scanning and protection', 'Update Purview endpoint DLP advanced classification settings')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        if ($updatesCap) {
            $savedSetting = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'daily bandwidth cap' -Read {
                Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                if ($null -eq $actual.SettingsByName -or -not $actual.SettingsByName.Contains('DailyBandwidthLimitInMB')) {
                    return $false
                }
                $actualRows = @($actual.SettingsByName['DailyBandwidthLimitInMB'])
                $actualCap = 0
                $actualRows.Count -eq 1 -and [int]::TryParse([string]$actualRows[0].Raw.Value, [ref]$actualCap) -and $actualCap -eq $DailyBandwidthLimitInMb
            }

            if ($PassThru) {
                return ConvertTo-PurviewEndpointDlpAdvancedClassificationSetting -EndpointSettings $savedSetting
            }
            return
        }
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpAdvancedClassificationSetting -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
