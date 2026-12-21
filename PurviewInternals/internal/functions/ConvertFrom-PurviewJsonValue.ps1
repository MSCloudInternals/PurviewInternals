function ConvertFrom-PurviewJsonValue {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [AllowNull()]
        [object]$Value
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -isnot [string]) {
        return $Value
    }

    $trimmedValue = $Value.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedValue)) {
        return $null
    }

    if (-not ($trimmedValue.StartsWith('{') -or $trimmedValue.StartsWith('['))) {
        return $Value
    }

    try {
        return $trimmedValue | ConvertFrom-Json -Depth 100 -ErrorAction Stop
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw 'Failed to parse a Purview JSON value.'
    }
}
