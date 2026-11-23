function Set-PurviewEndpointDlpEvidenceCollectionSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [bool]$Enabled,

        [ValidateSet(7, 30, 60)]
        [int]$RetentionDays,

        [string]$TenantId,

        [switch]$PassThru
    )

    if (-not $PSBoundParameters.ContainsKey('Enabled') -and -not $PSBoundParameters.ContainsKey('RetentionDays')) {
        throw 'Specify at least one evidence collection setting to update.'
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)
    $updatedSettings = @()
    $settingName = 'EvidenceStoreSettings'
    $currentSettingRecord = @($existingSettings | Where-Object { $_.PSObject.Properties.Name -contains 'Setting' -and [string]$_.Setting -eq $settingName })[0]
    $currentValueRecord = if ($null -ne $currentSettingRecord) { $currentSettingRecord.Value } else { $null }
    $desiredEnabled = if ($PSBoundParameters.ContainsKey('Enabled')) { $Enabled } elseif ($null -ne $currentValueRecord.FileEvidenceIsEnabled) { [bool]$currentValueRecord.FileEvidenceIsEnabled } else { $null }
    $desiredRetentionDays = if ($PSBoundParameters.ContainsKey('RetentionDays')) { $RetentionDays } elseif ($null -ne $currentValueRecord.NumberOfDaysToRetain) { [int]$currentValueRecord.NumberOfDaysToRetain } else { $null }
    $settingUpdated = $false
    $currentEnabled = $null
    $currentRetentionDays = $null

    foreach ($setting in $existingSettings) {
        if ($setting.PSObject.Properties.Name -contains 'Setting' -and [string]$setting.Setting -eq $settingName) {
            if (-not $settingUpdated) {
                $currentEnabled = $setting.Value.FileEvidenceIsEnabled
                $currentRetentionDays = $setting.Value.NumberOfDaysToRetain

                $updatedSetting = [ordered]@{}
                foreach ($property in @($setting.PSObject.Properties)) {
                    $updatedSetting[$property.Name] = $property.Value
                }

                $value = [ordered]@{}
                foreach ($property in @($setting.Value.PSObject.Properties)) {
                    $value[$property.Name] = $property.Value
                }

                if ($PSBoundParameters.ContainsKey('Enabled') -or $null -ne $desiredEnabled) {
                    $value['FileEvidenceIsEnabled'] = $desiredEnabled
                }

                if ($PSBoundParameters.ContainsKey('RetentionDays') -or $null -ne $desiredRetentionDays) {
                    $value['NumberOfDaysToRetain'] = $desiredRetentionDays
                }

                $updatedSetting['Setting'] = $settingName
                $updatedSetting['Value'] = [pscustomobject]$value
                $updatedSettings += [pscustomobject]$updatedSetting
                $settingUpdated = $true
            }

            continue
        }

        $updatedSettings += $setting
    }

    if (-not $settingUpdated) {
        $updatedSettings += [pscustomobject][ordered]@{
            Value   = [pscustomobject][ordered]@{
                FileEvidenceIsEnabled = $desiredEnabled
                NumberOfDaysToRetain  = $desiredRetentionDays
            }
            Setting = $settingName
        }
    }

    if ($currentEnabled -eq $desiredEnabled -and $currentRetentionDays -eq $desiredRetentionDays) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpEvidenceCollectionSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess('EvidenceStoreSettings', 'Update Purview endpoint DLP evidence collection setting')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpEvidenceCollectionSetting -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
