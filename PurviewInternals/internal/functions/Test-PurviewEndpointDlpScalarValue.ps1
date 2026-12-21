function Test-PurviewEndpointDlpScalarValue {
    param(
        [object]$Value,

        [object]$Expected
    )

    if ($Expected -is [bool]) {
        return ($Value -is [string] -or $Value -is [bool]) -and [string]$Value -eq [string]$Expected
    }

    $parsed = 0
    return ($Value -is [string] -or $Value -is [int] -or $Value -is [long]) -and
        [int]::TryParse([string]$Value, [ref]$parsed) -and $parsed -eq $Expected
}
