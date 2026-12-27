function Set-PurviewEndpointDlpDefaultPathExclusionSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP default path exclusion setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform 'Windows' -Enabled $true -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP default path exclusion setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)
        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $desiredValue = ([string]$Enabled).ToLowerInvariant()
        $settingUpdated = $false
        $currentValue = $null

        foreach ($setting in $existingSettings) {
            if ($setting.PSObject.Properties.Name -contains 'Setting' -and [string]$setting.Setting -eq $platformMetadata.DefaultSettingName) {
                if (-not $settingUpdated) {
                    $currentValue = [string]$setting.Value

                    $updatedSetting = [ordered]@{}
                    foreach ($property in @($setting.PSObject.Properties)) {
                        $updatedSetting[$property.Name] = $property.Value
                    }

                    $updatedSetting['Setting'] = $platformMetadata.DefaultSettingName
                    $updatedSetting['Value'] = $desiredValue
                    $updatedSettings.Add([pscustomobject]$updatedSetting)
                    $settingUpdated = $true
                }

                continue
            }

            $updatedSettings.Add($setting)
        }

        if (-not $settingUpdated) {
            $updatedSettings.Add([pscustomobject][ordered]@{
                Value   = $desiredValue
                Setting = $platformMetadata.DefaultSettingName
            })
        }

        if ($currentValue -eq $desiredValue) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpDefaultPathExclusionSetting -Platform $Platform -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess($Enabled, "Update Purview endpoint DLP $($platformMetadata.Platform) default path exclusion setting")) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName "$($platformMetadata.Platform) endpoint DLP default path exclusions" -Read {
                Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                if (-not (Test-PurviewEndpointDlpSettingsRecord -Record $actual.Raw)) {
                    return $false
                }

                $rows = @($actual.SettingsByName[$platformMetadata.DefaultSettingName])
                $rows.Count -eq 1 -and (Test-PurviewEndpointDlpScalarValue -Value $rows[0].Raw.Value -Expected $Enabled)
            }
            if ($PassThru) {
                return ConvertTo-PurviewEndpointDlpDefaultPathExclusionSetting -EndpointSettings $saved -PlatformMetadata $platformMetadata
            }
            return
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpDefaultPathExclusionSetting -Platform $Platform -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
