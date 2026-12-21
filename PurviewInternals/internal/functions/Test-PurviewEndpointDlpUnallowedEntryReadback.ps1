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

    $jsonOptions = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 128 }
    $matchesProperties = {
        param($Row, $Entry)

        foreach ($property in $Entry.PSObject.Properties) {
            if ($property.Name -in 'Setting', 'Value', 'Executable' -or $property.Name -like '@odata.*') {
                continue
            }

            $actual = $Row.PSObject.Properties[$property.Name]
            if ($null -eq $actual) {
                return $false
            }
            if ($property.Name -eq 'FfeEnabled' -and
                ($property.Value -is [bool] -or $property.Value -is [string]) -and
                [string]$property.Value -in 'true', 'false') {
                if (-not (Test-PurviewEndpointDlpScalarValue -Value $actual.Value -Expected ([bool]::Parse([string]$property.Value)))) {
                    return $false
                }
                continue
            }

            $expectedJson = ConvertTo-Json -InputObject $property.Value -Depth 100 -Compress
            $actualJson = ConvertTo-Json -InputObject $actual.Value -Depth 100 -Compress
            $expectedNode = [System.Text.Json.Nodes.JsonNode]::Parse($expectedJson, $null, $jsonOptions)
            $actualNode = [System.Text.Json.Nodes.JsonNode]::Parse($actualJson, $null, $jsonOptions)
            if (-not [System.Text.Json.Nodes.JsonNode]::DeepEquals($expectedNode, $actualNode)) {
                return $false
            }
        }
        return $true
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
            if ($row.Setting -eq $entry.Setting -and $row.Value -ceq $entry.Value -and $row.Executable -eq $entry.Executable -and
                (& $matchesProperties $row $entry)) {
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
