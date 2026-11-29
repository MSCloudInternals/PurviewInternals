function Test-PurviewEndpointDlpScalarReadback {
    param(
        [System.Collections.IDictionary]$SettingsByName,

        [hashtable]$Expected
    )

    foreach ($name in $Expected.Keys) {
        if ($null -eq $SettingsByName -or -not $SettingsByName.Contains($name)) {
            return $false
        }

        $rows = @($SettingsByName[$name])
        if ($rows.Count -ne 1) {
            return $false
        }

        $value = $rows[0].Raw.Value
        if ($Expected[$name] -is [bool]) {
            if (($value -isnot [string] -and $value -isnot [bool]) -or
                [string]$value -ne [string]$Expected[$name]) {
                return $false
            }
        }
        else {
            $parsed = 0
            if (($value -isnot [string] -and $value -isnot [int] -and $value -isnot [long]) -or
                -not [int]::TryParse([string]$value, [ref]$parsed) -or $parsed -ne $Expected[$name]) {
                return $false
            }
        }
    }

    return $true
}
