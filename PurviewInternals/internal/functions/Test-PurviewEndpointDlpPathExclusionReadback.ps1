function Test-PurviewEndpointDlpPathExclusionReadback {
    param(
        [object]$Actual,
        [object]$PlatformMetadata,
        [string[]]$ExpectedPaths
    )

    if (-not (Test-PurviewEndpointDlpSettingsRecord -Record $Actual.Raw -PathSettingName $PlatformMetadata.SettingName)) {
        return $false
    }

    $remaining = [System.Collections.Generic.Dictionary[string, int]]::new($PlatformMetadata.Comparer)
    foreach ($path in $ExpectedPaths) {
        $remaining[$path] = 1 + $remaining[$path]
    }

    foreach ($entry in $Actual.SettingsByName[$PlatformMetadata.SettingName]) {
        $path = [string]$entry.Raw.Value
        if (-not $remaining.ContainsKey($path)) {
            return $false
        }
        if ($remaining[$path] -eq 1) {
            $null = $remaining.Remove($path)
        }
        else {
            $remaining[$path]--
        }
    }

    return $remaining.Count -eq 0
}
