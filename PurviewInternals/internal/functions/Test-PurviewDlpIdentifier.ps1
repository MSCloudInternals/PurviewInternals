function Test-PurviewDlpIdentifier {
    param(
        [object[]]$Values,

        [string]$Target
    )

    foreach ($value in $Values) {
        if ([string]::Equals([string]$value, $Target, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}
