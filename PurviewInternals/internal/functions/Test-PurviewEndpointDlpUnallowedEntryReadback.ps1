function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object]$Record,

        [object[]]$Actual,

        [object[]]$Requested,

        [switch]$Removed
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

    if ($Removed) {
        foreach ($row in $settings.Rows) {
            if ($row.Setting -in 'UnallowedApp', 'UnallowedBrowser' -and
                ($row.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Value) -or
                 $row.Executable -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Executable))) {
                return $false
            }
            foreach ($entry in $Requested) {
                if ($row.Setting -eq $entry.Setting -and
                    [string]$row.Value -eq [string]$entry.Value -and
                    [string]$row.Executable -eq [string]$entry.Executable) {
                    return $false
                }
            }
        }
        return $true
    }

    foreach ($entry in $Requested) {
        $byName = @($Actual | Where-Object { [string]$_.Raw.Value -eq [string]$entry.Value })
        if ($byName.Count -ne 1) {
            return $false
        }

        $row = $byName[0].Raw
        if ($row.Value -isnot [string] -or $row.Executable -isnot [string] -or
            $row.Executable -ne $entry.Executable) {
            return $false
        }
    }

    return $true
}
