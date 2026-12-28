function Set-PurviewEndpointDlpAdvancedClassificationSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP advanced classification setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpAdvancedClassificationSetting -DailyBandwidthLimitInMb 1000 -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP advanced classification setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$Enabled,

        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$BandwidthLimitEnabled,

        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[int]]$DailyBandwidthLimitInMb,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        # PowerShell retains previously bound keys after restoring pipeline parameter values.
        $explicitParameters = @($PSBoundParameters.Keys)
        $pipelineParameters = @('Enabled', 'BandwidthLimitEnabled', 'DailyBandwidthLimitInMb') | Where-Object { $_ -notin $explicitParameters }
    }

    process {
        $boundParameters = @{} + $PSBoundParameters
        foreach ($parameter in $pipelineParameters) {
            $null = $PSBoundParameters.Remove($parameter)
        }

        foreach ($parameter in 'Enabled', 'BandwidthLimitEnabled', 'DailyBandwidthLimitInMb') {
            if ($null -eq $boundParameters[$parameter]) {
                $boundParameters.Remove($parameter)
            }
        }

        if (-not $boundParameters.ContainsKey('Enabled') -and -not $boundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $boundParameters.ContainsKey('DailyBandwidthLimitInMb')) {
            throw 'Specify at least one advanced classification setting to update.'
        }

        $effectiveBandwidthLimitEnabled = $BandwidthLimitEnabled
        $effectiveDailyBandwidthLimitInMb = $DailyBandwidthLimitInMb
        if ($boundParameters.ContainsKey('Enabled') -and -not $Enabled) {
            $effectiveBandwidthLimitEnabled = $false
            $effectiveDailyBandwidthLimitInMb = 0
        }

        if ($boundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $effectiveBandwidthLimitEnabled) {
            $effectiveDailyBandwidthLimitInMb = 0
        }

        if ($null -ne $DailyBandwidthLimitInMb -and ($DailyBandwidthLimitInMb -lt 0)) {
            throw 'DailyBandwidthLimitInMb must be between 0 and 2147483647.'
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

        $settingsToApply = [ordered]@{}
        if ($boundParameters.ContainsKey('Enabled')) {
            $settingsToApply.AdvancedClassificationEnabled = $Enabled
        }
        if ($boundParameters.ContainsKey('BandwidthLimitEnabled')) {
            $settingsToApply.BandwidthLimitEnabled = $effectiveBandwidthLimitEnabled
        }
        $updatesCap = $boundParameters.ContainsKey('DailyBandwidthLimitInMb')
        $clearBandwidthCap = $boundParameters.ContainsKey('BandwidthLimitEnabled') -and -not $effectiveBandwidthLimitEnabled
        if ($clearBandwidthCap -and 'BandwidthLimitEnabled' -notin $explicitParameters -and
            'DailyBandwidthLimitInMb' -notin $explicitParameters -and -not ('Enabled' -in $explicitParameters -and -not $Enabled)) {
            # A disabled limit can retain a cap. Round-tripping it is not a request to clear it.
            $currentLimit = @($existingSettings | Where-Object Setting -eq 'BandwidthLimitEnabled')
            if ($currentLimit.Count -eq 1 -and
                (Test-PurviewEndpointDlpScalarValue -Value $currentLimit[0].Value -Expected $false)) {
                $effectiveDailyBandwidthLimitInMb = $DailyBandwidthLimitInMb
                $clearBandwidthCap = $false
            }
        }
        if ($updatesCap -or $clearBandwidthCap) {
            $settingsToApply.DailyBandwidthLimitInMB = $effectiveDailyBandwidthLimitInMb
        }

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
        $updatedSettings = [System.Collections.Generic.List[object]]::new()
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
                    $updatedSettings.Add([pscustomobject]$updatedSetting)
                    $seenSettings[$settingName] = $true
                }

                continue
            }

            $updatedSettings.Add($setting)
        }

        foreach ($settingName in $targetSettingNames) {
            if ($seenSettings.ContainsKey($settingName)) {
                continue
            }

            $updatedSettings.Add([pscustomobject][ordered]@{
                Value   = ([string]$settingsToApply[$settingName]).ToLowerInvariant()
                Setting = $settingName
            })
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
}
