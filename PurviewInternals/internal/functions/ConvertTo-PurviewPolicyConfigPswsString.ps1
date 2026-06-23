function ConvertTo-PurviewPolicyConfigPswsString {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$InputObject
    )

    if ($null -eq $InputObject) {
        return '{}'
    }

    $resolvedObject = if ($InputObject -is [string]) {
        ConvertFrom-PurviewJsonValue -Value $InputObject
    }
    else {
        $InputObject
    }

    if ($null -eq $resolvedObject) {
        return '{}'
    }

    if ($resolvedObject.PSObject.Properties.Name -contains 'Value' -and $resolvedObject.Value -is [string]) {
        $resolvedObject.Value = ConvertFrom-PurviewJsonValue -Value $resolvedObject.Value
    }

    return ($resolvedObject | ConvertTo-Json -Depth 25 -Compress)
}
