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
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $settingsToApply = [ordered]@{}
    if ($PSBoundParameters.ContainsKey('Enabled')) {
        $settingsToApply.AdvancedClassificationEnabled = $Enabled
    }
    if ($PSBoundParameters.ContainsKey('BandwidthLimitEnabled')) {
        $settingsToApply.BandwidthLimitEnabled = $BandwidthLimitEnabled
    }
    if ($PSBoundParameters.ContainsKey('DailyBandwidthLimitInMb') -or ($PSBoundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $BandwidthLimitEnabled)) {
        $settingsToApply.DailyBandwidthLimitInMB = $DailyBandwidthLimitInMb
    }

    $updatesCap = $PSBoundParameters.ContainsKey('DailyBandwidthLimitInMb')
    $capOnly = $updatesCap -and $settingsToApply.Count -eq 1
    $expectedSettings = $settingsToApply
    if ($updatesCap -and -not $capOnly) {
        $expectedSettings = Get-PurviewEndpointDlpScalarReadbackExpectation -Rows $existingSettings -Changes $settingsToApply -SiblingTypes @{
            AdvancedClassificationEnabled = [bool]
            BandwidthLimitEnabled = [bool]
            DailyBandwidthLimitInMB = [int]
        }
    }

    $currentMatchesDesired = $true
    foreach ($settingName in $settingsToApply.Keys) {
        $rows = @($existingSettings | Where-Object Setting -eq $settingName)
        if ($rows.Count -ne 1 -or -not (Test-PurviewEndpointDlpScalarValue -Value $rows[0].Value -Expected $settingsToApply[$settingName])) {
            $currentMatchesDesired = $false
            break
        }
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
                $updatedSetting['Value'] = ([string]$settingsToApply[$settingName]).ToLowerInvariant()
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
            Value   = ([string]$settingsToApply[$settingName]).ToLowerInvariant()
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

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings) -PreserveEndpointDlpWireRows

    if ($PSCmdlet.ShouldProcess('Advanced classification scanning and protection', 'Update Purview endpoint DLP advanced classification settings')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        if ($updatesCap) {
            $settingName = if ($capOnly) { 'daily bandwidth cap' } else { 'advanced classification settings' }
            $savedSetting = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName $settingName -Read {
                Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                (Test-PurviewEndpointDlpSettingsRecord -Record $actual.Raw) -and
                    (Test-PurviewEndpointDlpScalarReadback -SettingsByName $actual.SettingsByName -Expected $expectedSettings)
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
