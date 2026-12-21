function Test-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record
    )

    try {
        $settings = ConvertFrom-PurviewEndpointDlpSettingsRecord -Record $Record
    }
    catch {
        return $false
    }

    return $settings.IsUsable
}
