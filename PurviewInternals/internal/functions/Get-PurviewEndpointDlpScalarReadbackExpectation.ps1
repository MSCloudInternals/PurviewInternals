function Get-PurviewEndpointDlpScalarReadbackExpectation {
    param(
        [object[]]$Rows,
        [System.Collections.IDictionary]$Changes,
        [hashtable]$SiblingTypes
    )

    $expected = @{}
    foreach ($name in $Changes.Keys) {
        $expected[$name] = $Changes[$name]
    }

    foreach ($name in $SiblingTypes.Keys) {
        if ($expected.ContainsKey($name)) {
            continue
        }

        $siblings = @($Rows | Where-Object Setting -eq $name)
        if ($siblings.Count -eq 0) {
            $expected[$name] = $null
            continue
        }

        $value = $siblings[0].Value
        $parsed = $null
        if ($SiblingTypes[$name] -eq [bool]) {
            $boolean = $false
            if ([bool]::TryParse([string]$value, [ref]$boolean)) {
                $parsed = $boolean
            }
        }
        else {
            $number = 0
            if ([int]::TryParse([string]$value, [ref]$number)) {
                $parsed = $number
            }
        }

        if ($siblings.Count -ne 1 -or $null -eq $parsed -or
            -not (Test-PurviewEndpointDlpScalarValue -Value $value -Expected $parsed)) {
            throw 'Purview PolicyConfig did not include a valid scalar value for a setting that must be preserved.'
        }
        $expected[$name] = $parsed
    }

    return $expected
}
