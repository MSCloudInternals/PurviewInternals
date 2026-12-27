function Set-PurviewEndpointDlpAuditFileActivitySetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP audit file activity setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP audit file activity setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)
        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $settingName = 'AuditFileActivity'
        $desiredValue = ([string]$Enabled).ToLowerInvariant()
        $settingUpdated = $false
        $currentValue = $null

        foreach ($setting in $existingSettings) {
            if ($setting.PSObject.Properties.Name -contains 'Setting' -and [string]$setting.Setting -eq $settingName) {
                $baselineValue = $setting.PSObject.Properties['Value'].Value
                if ($baselineValue -isnot [bool] -and
                    -not ($baselineValue -is [string] -and $baselineValue -match '\A(?:true|false)\z')) {
                    throw 'Purview PolicyConfig included an invalid Boolean value for AuditFileActivity.'
                }
                if (-not $settingUpdated) {
                    $currentValue = [string]$baselineValue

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
                $setting = @(Get-PurviewEndpointDlpAuditFileActivitySetting -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess($Enabled, 'Update Purview endpoint DLP audit file activity setting')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpAuditFileActivitySetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
