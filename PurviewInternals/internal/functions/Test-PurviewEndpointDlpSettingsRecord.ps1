function Test-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record,
        [string]$PathSettingName
    )

    if ($null -eq $Record) {
        return $false
    }

    $psws = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws'].Value
    $fallback = $Record.PSObject.Properties['EndpointDlpGlobalSettings'].Value
    $usePsws = $null -ne $psws -and @($psws).Count -gt 0
    if ($usePsws) {
        $rows = $psws
    }
    elseif ($fallback -is [System.Collections.IList]) {
        $rows = $fallback
    }
    elseif (-not [string]::IsNullOrWhiteSpace([string]$fallback)) {
        if ($fallback -isnot [string] -or -not $fallback.TrimStart().StartsWith('[')) {
            return $false
        }

        try {
            $rows = ConvertFrom-Json -InputObject $fallback -Depth 100 -NoEnumerate -ErrorAction Stop
        }
        catch {
            return $false
        }
    }
    else {
        $rows = $psws
    }

    if ($rows -isnot [System.Collections.IList]) {
        return $false
    }

    $hasSetting = $false
    foreach ($row in $rows) {
        if ($null -eq $row) {
            return $false
        }

        if ($usePsws -and $row -is [string]) {
            if (-not $row.TrimStart().StartsWith('{')) {
                return $false
            }

            try {
                $row = ConvertFrom-PurviewJsonValue -Value $row
            }
            catch {
                return $false
            }
        }

        # Legacy records can contain an empty object alongside actual settings.
        if ($row -is [pscustomobject] -and @($row.PSObject.Properties).Count -eq 0) {
            continue
        }

        $name = $row.PSObject.Properties['Setting'].Value
        if ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name)) {
            return $false
        }
        $hasSetting = $true

        if ($name -eq $PathSettingName) {
            $value = $row.PSObject.Properties['Value']
            if ($null -eq $value -or ($null -ne $value.Value -and $value.Value -isnot [string])) {
                return $false
            }
        }
    }

    return $rows.Count -eq 0 -or $hasSetting
}
