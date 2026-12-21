function Test-PurviewEndpointDlpScalarReadback {
    param(
        [System.Collections.IDictionary]$SettingsByName,

        [hashtable]$Expected
    )

    foreach ($name in $Expected.Keys) {
        $rows = @()
        if ($null -ne $SettingsByName -and $SettingsByName.Contains($name)) {
            $rows = @($SettingsByName[$name])
        }
        if ($null -eq $Expected[$name]) {
            if ($rows.Count -ne 0) {
                return $false
            }
            continue
        }
        if ($rows.Count -ne 1 -or -not (Test-PurviewEndpointDlpScalarValue -Value $rows[0].Raw.Value -Expected $Expected[$name])) {
            return $false
        }
    }

    return $true
}
