function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object]$Record,
        [object[]]$Expected,
        [string]$RemovedSetting,
        [string[]]$Name,
        [string[]]$Executable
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

    $restrictionNames = 'UnallowedApp', 'UnallowedBrowser'
    $remaining = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Expected) {
        if ($row.Setting -in $restrictionNames) {
            $remaining.Add($row)
        }
    }

    foreach ($row in $settings.Rows) {
        if ($row.Setting -notin $restrictionNames) {
            continue
        }

        if ($RemovedSetting -eq $row.Setting -and
            (Test-PurviewEndpointDlpUnallowedEntryFilter -Row $row -Name $Name -Executable $Executable)) {
            return $false
        }

        $matchIndex = -1
        for ($index = 0; $index -lt $remaining.Count; $index++) {
            $entry = $remaining[$index]
            if ($row.Setting -eq $entry.Setting -and $row.Value -ceq $entry.Value -and $row.Executable -eq $entry.Executable) {
                $matchIndex = $index
                break
            }
        }
        if ($matchIndex -lt 0) {
            return $false
        }
        $remaining.RemoveAt($matchIndex)
    }

    return $remaining.Count -eq 0
}
