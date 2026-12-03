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
        if ($rows.Count -ne 1 -or -not (Test-PurviewEndpointDlpScalarValue -Value $rows[0].Raw.Value -Expected $Expected[$name])) {
            return $false
        }
    }

    return $true
}
