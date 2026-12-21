function ConvertFrom-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record,

        [switch]$AllowSingleton
    )

    $endpointSettings = @()
    $originalPswsRows = [System.Collections.Generic.Dictionary[object, string]]::new([System.Collections.Generic.ReferenceEqualityComparer]::Instance)
    $hasUsableSettings = $false
    $unreadableSettings = 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
    $readJson = {
        param([string]$Json)
        try {
            ConvertFrom-Json -InputObject $Json -Depth 100 -NoEnumerate -DateKind String -ErrorAction Stop
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            throw $unreadableSettings
        }
    }
    $pswsProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws']
    $fallbackProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettings']
    if ($null -ne $pswsProperty -or $null -ne $fallbackProperty) {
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
                    $settingsRows = & $readJson $fallbackSettings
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
        foreach ($sourceRow in $settingsRows) {
            $row = $sourceRow
            if ($usePsws -and $sourceRow -is [string] -and $sourceRow.TrimStart().StartsWith('{')) {
                $row = & $readJson $sourceRow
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
                if ($setting -in 'PathExclusion', 'MacPathExclusion' -and $row.Value -isnot [string]) {
                    throw $unreadableSettings
                }
                if ($setting -in 'UnallowedApp', 'UnallowedBrowser' -and
                    ($row.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Value) -or
                     $row.Executable -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Executable))) {
                    throw $unreadableSettings
                }
                $hasUsableSettings = $true
            }
            if ($sourceRow -is [string]) {
                $originalPswsRows.Add($row, $sourceRow)
            }
            $endpointSettings += $row
        }
    }

    return [pscustomobject]@{
        Rows     = @($endpointSettings)
        IsUsable = $hasUsableSettings
        OriginalPswsRows = $originalPswsRows
    }
}
