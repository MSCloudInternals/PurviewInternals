function ConvertTo-PurviewRequestJson {
    param(
        [object]$InputObject,

        [int]$Depth,

        [string]$Description
    )

    try {
        $json = ConvertTo-Json -InputObject $InputObject -Depth $Depth -Compress -ErrorAction Stop -WarningVariable jsonWarnings -WarningAction SilentlyContinue
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw "Could not serialize $Description as JSON."
    }

    if ($jsonWarnings) {
        throw "Cannot serialize $Description because it exceeds the JSON depth limit of $Depth."
    }
    return $json
}
