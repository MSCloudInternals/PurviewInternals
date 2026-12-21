function Get-PurviewEndpointDlpUnallowedEntryMutation {
    param(
        [object[]]$Rows,
        [string]$SettingName,
        [System.Collections.IDictionary]$Requested
    )

    $targets = @{}
    foreach ($name in $Requested.Keys) {
        $matching = @($Rows | Where-Object { $_.Setting -eq $SettingName -and $_.Value -eq $name })
        if ($matching.Count) {
            $exact = $matching | Where-Object Value -CEQ $name | Select-Object -First 1
            $targets[$name] = ($exact ?? $matching[0]).Value
        }
    }

    $changed = $false
    $updatedRows = @(
        foreach ($row in $Rows) {
            if ($row.Setting -ne $SettingName -or -not $targets.ContainsKey($row.Value) -or
                $row.Value -cne $targets[$row.Value] -or $row.Executable -eq $Requested[$row.Value].Executable) {
                $row
                continue
            }

            $updated = [ordered]@{}
            foreach ($property in $row.PSObject.Properties) {
                $updated[$property.Name] = $property.Value
            }
            $updated.Executable = $Requested[$row.Value].Executable
            [pscustomobject]$updated
            $changed = $true
        }

        foreach ($name in $Requested.Keys) {
            if (-not $targets.ContainsKey($name)) {
                $Requested[$name]
                $changed = $true
            }
        }
    )

    return [pscustomobject]@{ Rows = $updatedRows; Changed = $changed }
}
