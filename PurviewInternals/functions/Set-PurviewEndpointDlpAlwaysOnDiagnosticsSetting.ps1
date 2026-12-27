function Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP always-on diagnostics setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -MaximumStoragePerDeviceInMb 1024 -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP always-on diagnostics setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$Enabled,

        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[int]]$RetentionDays,

        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[int]]$MaximumStoragePerDeviceInMb,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        # PowerShell retains previously bound keys after restoring pipeline parameter values.
        $explicitParameters = @($PSBoundParameters.Keys)
        $pipelineParameters = @('Enabled', 'RetentionDays', 'MaximumStoragePerDeviceInMb') | Where-Object { $_ -notin $explicitParameters }
    }

    process {
        $boundParameters = @{} + $PSBoundParameters
        foreach ($parameter in $pipelineParameters) {
            $null = $PSBoundParameters.Remove($parameter)
        }

        foreach ($parameter in 'Enabled', 'RetentionDays', 'MaximumStoragePerDeviceInMb') {
            if ($null -eq $boundParameters[$parameter]) {
                $boundParameters.Remove($parameter)
            }
        }

        if (
            -not $boundParameters.ContainsKey('Enabled') -and
            -not $boundParameters.ContainsKey('RetentionDays') -and
            -not $boundParameters.ContainsKey('MaximumStoragePerDeviceInMb')
        ) {
            throw 'Specify at least one always-on diagnostics setting to update.'
        }

        if ($boundParameters.ContainsKey('RetentionDays') -and $RetentionDays -notin 30, 60, 90) {
            throw 'RetentionDays must be one of 30, 60, 90.'
        }

        if ($null -ne $MaximumStoragePerDeviceInMb -and ($MaximumStoragePerDeviceInMb -lt 500 -or $MaximumStoragePerDeviceInMb -gt 1500)) {
            throw 'MaximumStoragePerDeviceInMb must be between 500 and 1500.'
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

        $settingsToApply = [ordered]@{}
        if ($boundParameters.ContainsKey('Enabled')) {
            $settingsToApply.TraceEventMonitoringEnabled = $Enabled
        }
        if ($boundParameters.ContainsKey('RetentionDays')) {
            $settingsToApply.TraceFileRetentionInDays = $RetentionDays
        }
        if ($boundParameters.ContainsKey('MaximumStoragePerDeviceInMb')) {
            $settingsToApply.TraceFolderSizeLimitInMB = $MaximumStoragePerDeviceInMb
        }

        $updatesCap = $boundParameters.ContainsKey('MaximumStoragePerDeviceInMb')
        $capOnly = $updatesCap -and $settingsToApply.Count -eq 1
        $expectedSettings = $settingsToApply
        if ($updatesCap -and -not $capOnly) {
            $expectedSettings = Get-PurviewEndpointDlpScalarReadbackExpectation -Rows $existingSettings -Changes $settingsToApply -SiblingTypes @{
                TraceEventMonitoringEnabled = [bool]
                TraceFileRetentionInDays = [int]
                TraceFolderSizeLimitInMB = [int]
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
                    $updatedSetting['Value'] = ([string]$settingsToApply[$settingName]).ToLowerInvariant()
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
                    Value   = ([string]$settingsToApply[$settingName]).ToLowerInvariant()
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

                    (Test-PurviewEndpointDlpSettingsRecord -Record $actual.Raw) -and
                        (Test-PurviewEndpointDlpScalarReadback -SettingsByName $actual.SettingsByName -Expected $expectedSettings)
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
}
