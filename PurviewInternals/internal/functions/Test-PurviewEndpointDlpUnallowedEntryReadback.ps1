function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object]$Record,

        [object[]]$Actual,

        [object[]]$Requested,

        [switch]$Removed
    )

    if (-not (Test-PurviewEndpointDlpSettingsRecord -Record $Record)) {
        return $false
    }

    foreach ($entry in $Requested) {
        $byName = @($Actual | Where-Object { [string]$_.Raw.Value -eq [string]$entry.Value })
        $matchingExecutable = @($byName | Where-Object { [string]$_.Raw.Executable -eq [string]$entry.Executable })
        if ($Removed) {
            if ($matchingExecutable.Count -gt 0) {
                return $false
            }
        }
        elseif ($byName.Count -ne 1 -or $matchingExecutable.Count -ne 1) {
            return $false
        }
    }

    return $true
}
