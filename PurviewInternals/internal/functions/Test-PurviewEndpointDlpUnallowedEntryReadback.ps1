function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object]$Record,

        [object[]]$Actual,

        [object[]]$Requested,

        [switch]$Removed
    )

    $psws = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws'].Value
    $fallback = $Record.PSObject.Properties['EndpointDlpGlobalSettings'].Value
    $hasSettings = $psws -is [System.Collections.IList] -or
        $fallback -is [System.Collections.IList] -or
        ($fallback -is [string] -and $fallback.TrimStart().StartsWith('['))
    if (-not $hasSettings) {
        return $false
    }

    if ($Removed) {
        # Follow PSWS precedence and compare the raw rows that we validate.
        $usePsws = $null -ne $psws -and @($psws).Count -gt 0
        $rows = $psws
        if (-not $usePsws) {
            if ($fallback -is [System.Collections.IList]) {
                $rows = $fallback
            }
            elseif ($fallback -is [string] -and $fallback.TrimStart().StartsWith('[')) {
                $rows = ConvertFrom-Json -InputObject $fallback -Depth 100 -NoEnumerate -ErrorAction Stop
            }
            elseif ($null -ne $fallback -and ($fallback -isnot [string] -or -not [string]::IsNullOrWhiteSpace($fallback))) {
                return $false
            }
        }

        if ($rows -isnot [System.Collections.IList]) {
            return $false
        }

        $hasValidRows = $false
        foreach ($row in $rows) {
            if ($usePsws -and $row -is [string] -and $row.TrimStart().StartsWith('{')) {
                $row = ConvertFrom-PurviewJsonValue -Value $row
            }
            if ($row -isnot [pscustomobject]) {
                return $false
            }
            if (@($row.PSObject.Properties).Count -eq 0) {
                continue
            }
            if ($row.Setting -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Setting)) {
                return $false
            }
            if ($row.Setting -in 'UnallowedApp', 'UnallowedBrowser' -and
                ($row.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Value) -or
                 $row.Executable -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Executable))) {
                return $false
            }
            $hasValidRows = $true
            foreach ($entry in $Requested) {
                if ($row.Setting -eq $entry.Setting -and
                    [string]$row.Value -eq [string]$entry.Value -and
                    [string]$row.Executable -eq [string]$entry.Executable) {
                    return $false
                }
            }
        }
        return ($rows.Count -eq 0 -or $hasValidRows)
    }

    foreach ($entry in $Requested) {
        $byName = @($Actual | Where-Object { [string]$_.Raw.Value -eq [string]$entry.Value })
        $matchingExecutable = @($byName | Where-Object { [string]$_.Raw.Executable -eq [string]$entry.Executable })
        if ($byName.Count -ne 1 -or $matchingExecutable.Count -ne 1) {
            return $false
        }
    }

    return $true
}
