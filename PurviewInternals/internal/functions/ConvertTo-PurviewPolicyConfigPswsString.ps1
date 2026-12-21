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

    return ConvertTo-Json -InputObject $InputObject -Depth 100 -Compress
}
