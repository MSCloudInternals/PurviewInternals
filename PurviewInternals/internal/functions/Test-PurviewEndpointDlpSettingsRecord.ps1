function Test-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record,
        [string]$PathSettingName
    )

    try {
        $settings = ConvertFrom-PurviewEndpointDlpSettingsRecord -Record $Record
    }
    catch {
        return $false
    }

    if (-not $settings.IsUsable) {
        return $false
    }

    if ($PathSettingName) {
        foreach ($row in $settings.Rows) {
            if ($row.Setting -eq $PathSettingName) {
                $value = $row.PSObject.Properties['Value']
                if ($null -eq $value -or ($null -ne $value.Value -and $value.Value -isnot [string])) {
                    return $false
                }
            }
        }
    }

    return $true
}
