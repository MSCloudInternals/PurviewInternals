function ConvertTo-PurviewEndpointDlpPathExclusion {
    param(
        [object]$Setting,
        [object]$PlatformMetadata
    )

    $defaultExclusionsEnabled = $null
    if ($setting.PSObject.Properties.Name -contains $platformMetadata.DefaultSettingName) {
        $defaultExclusionsEnabled = $setting.($platformMetadata.DefaultSettingName)
    }

    $rawSettings = @()
    if (
        $setting.PSObject.Properties.Name -contains 'SettingsByName' -and
        $null -ne $setting.SettingsByName -and
        $setting.SettingsByName.Contains($platformMetadata.SettingName)
    ) {
        $rawSettings = @($setting.SettingsByName[$platformMetadata.SettingName])
    }

    $output = foreach ($entry in $rawSettings) {
        $resolvedPath = $null
        if ($entry.PSObject.Properties.Name -contains 'Value' -and -not [string]::IsNullOrWhiteSpace([string]$entry.Value)) {
            $resolvedPath = [string]$entry.Value
        }

        if ([string]::IsNullOrWhiteSpace($resolvedPath)) {
            continue
        }

        [pscustomobject][ordered]@{
            Platform                 = $platformMetadata.Platform
            Path                     = $resolvedPath
            DefaultExclusionsEnabled = $defaultExclusionsEnabled
            Raw                      = if ($entry.PSObject.Properties.Name -contains 'Raw') { $entry.Raw } else { $entry }
        }
    }

    return @($output)
}
