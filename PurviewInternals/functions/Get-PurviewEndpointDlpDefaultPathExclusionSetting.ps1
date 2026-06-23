function Get-PurviewEndpointDlpDefaultPathExclusionSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [string]$TenantId
    )

    $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $enabled = $null
    if ($endpointSettings.PSObject.Properties.Name -contains $platformMetadata.DefaultSettingName) {
        $enabled = $endpointSettings.($platformMetadata.DefaultSettingName)
    }

    return [pscustomobject][ordered]@{
        Platform   = $platformMetadata.Platform
        Enabled    = $enabled
        Description = if ($enabled) {
            "Recommended path exclusions are included for $($platformMetadata.Platform) endpoint DLP."
        }
        else {
            "Recommended path exclusions are not included for $($platformMetadata.Platform) endpoint DLP."
        }
        RawSetting = @($endpointSettings.SettingsByName[$platformMetadata.DefaultSettingName])[0]
    }
}
