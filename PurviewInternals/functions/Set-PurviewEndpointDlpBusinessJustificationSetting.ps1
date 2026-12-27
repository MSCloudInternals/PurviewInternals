function Set-PurviewEndpointDlpBusinessJustificationSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP business justification setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpBusinessJustificationSetting -Mode 'OnlyShowDefaultOptions' -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP business justification setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [ValidateSet('ShowDefaultOptionsAndCustomTextBox', 'OnlyShowDefaultOptions', 'OnlyShowCustomTextBox')]
        [string]$Mode,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $modeMap = @{
            ShowDefaultOptionsAndCustomTextBox = '1'
            OnlyShowDefaultOptions             = '2'
            OnlyShowCustomTextBox              = '3'
        }

        $desiredValue = $modeMap[$Mode]
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)
        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $settingName = 'CustomBusinessJustificationNotification'
        $settingUpdated = $false
        $currentValue = $null

        foreach ($setting in $existingSettings) {
            if ($setting.PSObject.Properties.Name -contains 'Setting' -and [string]$setting.Setting -eq $settingName) {
                if (-not $settingUpdated) {
                    $currentValue = [string]$setting.Value

                    $updatedSetting = [ordered]@{}
                    foreach ($property in @($setting.PSObject.Properties)) {
                        $updatedSetting[$property.Name] = $property.Value
                    }

                    $updatedSetting['Setting'] = $settingName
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
                Setting = $settingName
            })
        }

        if ($currentValue -eq $desiredValue) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpBusinessJustificationSetting -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess($Mode, 'Update Purview endpoint DLP business justification setting')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpBusinessJustificationSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
