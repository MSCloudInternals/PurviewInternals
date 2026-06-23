function Set-PurviewEndpointDlpNetworkShareCoverageSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $existingSettings = @($state.EndpointDlpSettings)
    $updatedSettings = @()
    $settingName = 'NetworkPathEnforcementEnabled'
    $desiredValue = ([string]$Enabled).ToLowerInvariant()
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
                $updatedSettings += [pscustomobject]$updatedSetting
                $settingUpdated = $true
            }

            continue
        }

        $updatedSettings += $setting
    }

    if (-not $settingUpdated) {
        $updatedSettings += [pscustomobject][ordered]@{
            Value   = $desiredValue
            Setting = $settingName
        }
    }

    if ($currentValue -eq $desiredValue) {
        if ($PassThru) {
            return Get-PurviewEndpointDlpNetworkShareCoverageSetting -TenantId $TenantId
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess($Enabled, 'Update Purview endpoint DLP network share coverage setting')) {
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewEndpointDlpNetworkShareCoverageSetting -TenantId $TenantId
    }
}
