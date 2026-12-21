function Get-PurviewEndpointDlpUnallowedEntryMutation {
    param(
        [object[]]$Rows,
        [string]$SettingName,
        [object[]]$Requested
    )

    $requestedByName = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $Requested) {
        if ($requestedByName.Contains($entry.Value)) {
            throw 'Each -Name value must be unique within a request. Names are compared case-insensitively.'
        }
        $requestedByName.Add($entry.Value, $entry)
    }

    $targets = @{}
    foreach ($name in $requestedByName.Keys) {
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
                $row.Value -cne $targets[$row.Value] -or $row.Executable -eq $requestedByName[$row.Value].Executable) {
                $row
                continue
            }

            $updated = [ordered]@{}
            foreach ($property in $row.PSObject.Properties) {
                $updated[$property.Name] = $property.Value
            }
            $updated.Executable = $requestedByName[$row.Value].Executable
            [pscustomobject]$updated
            $changed = $true
        }

        foreach ($name in $requestedByName.Keys) {
            if (-not $targets.ContainsKey($name)) {
                $requestedByName[$name]
                $changed = $true
            }
        }
    )

    return [pscustomobject]@{ Rows = $updatedRows; Changed = $changed }
}
