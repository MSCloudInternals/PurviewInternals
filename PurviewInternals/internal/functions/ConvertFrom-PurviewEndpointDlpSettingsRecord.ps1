function ConvertFrom-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record,

        [switch]$AllowSingleton
    )

    $endpointSettings = @()
    $hasUsableSettings = $false
    $pswsProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws']
    $fallbackProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettings']
    if ($null -ne $pswsProperty -or $null -ne $fallbackProperty) {
        $unreadableSettings = 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
        $pswsSettings = $pswsProperty.Value
        $fallbackSettings = $fallbackProperty.Value
        $usePsws = $null -ne $pswsSettings -and @($pswsSettings).Count -gt 0
        $settingsRows = $pswsSettings
        if (-not $usePsws) {
            if ($fallbackSettings -is [System.Collections.IList] -or ($AllowSingleton -and $fallbackSettings -is [pscustomobject])) {
                $settingsRows = $fallbackSettings
            }
            elseif ($null -ne $fallbackSettings) {
                if ($fallbackSettings -isnot [string]) {
                    throw $unreadableSettings
                }
                if (-not [string]::IsNullOrWhiteSpace($fallbackSettings)) {
                    $json = $fallbackSettings.TrimStart()
                    if (-not ($json.StartsWith('[') -or ($AllowSingleton -and $json.StartsWith('{')))) {
                        throw $unreadableSettings
                    }
                    $settingsRows = ConvertFrom-Json -InputObject $fallbackSettings -Depth 100 -NoEnumerate -ErrorAction Stop
                }
            }
        }

        # Evidence collection also accepts a single settings object.
        if ($AllowSingleton -and ($settingsRows -is [pscustomobject] -or
            ($usePsws -and $settingsRows -is [string] -and $settingsRows.TrimStart().StartsWith('{')))) {
            $settingsRows = @($settingsRows)
        }

        if ($settingsRows -isnot [System.Collections.IList]) {
            throw $unreadableSettings
        }
        $hasUsableSettings = $settingsRows.Count -eq 0
        foreach ($row in $settingsRows) {
            if ($usePsws -and $row -is [string] -and $row.TrimStart().StartsWith('{')) {
                $row = ConvertFrom-PurviewJsonValue -Value $row
            }
            if ($row -isnot [pscustomobject]) {
                throw $unreadableSettings
            }

            # Native payloads can include empty object placeholders.
            $setting = $row.PSObject.Properties['Setting'].Value
            if (@($row.PSObject.Properties).Count -gt 0) {
                if ($setting -isnot [string] -or [string]::IsNullOrWhiteSpace($setting)) {
                    throw $unreadableSettings
                }
                $hasUsableSettings = $true
            }
            $endpointSettings += $row
        }
    }

    return [pscustomobject]@{
        Rows     = @($endpointSettings)
        IsUsable = $hasUsableSettings
    }
}
