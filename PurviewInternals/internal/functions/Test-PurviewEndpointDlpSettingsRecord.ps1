function Test-PurviewEndpointDlpSettingsRecord {
    param([object]$Record)

    $psws = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws'].Value
    $fallback = $Record.PSObject.Properties['EndpointDlpGlobalSettings'].Value
    if ($null -ne $psws -and @($psws).Count -gt 0) {
        return $psws -is [System.Collections.IList]
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$fallback)) {
        return $fallback -is [System.Collections.IList] -or
            ($fallback -is [string] -and $fallback.TrimStart().StartsWith('['))
    }

    return $psws -is [System.Collections.IList] -or $fallback -is [System.Collections.IList]
}
