function Resolve-PurviewGraphNextLink {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$NextLink,

        [Parameter(Mandatory)]
        [ValidateSet('directory/administrativeUnits', 'sites')]
        [string]$Collection,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]]$SeenLinks
    )

    # Rebuild the registered route. Only the opaque query comes from the response.
    $path = "/v1.0/$Collection"
    $prefix = '^(?:https://graph\.microsoft\.com(?::443)?|(?:https://purview\.microsoft\.com(?::443)?)?/apiproxy/msgraph)'
    if ($NextLink -isnot [string] -or $NextLink -match '[\\#\s\p{Cc}]' -or
        $NextLink -notmatch ($prefix + [regex]::Escape($path) + '(\?.+)\z')) {
        throw 'Invalid Purview Graph continuation destination.'
    }

    $uri = "https://purview.microsoft.com/apiproxy/msgraph$path$($Matches[1])"
    # Include the registered first page in the 1,000-page limit.
    if ($SeenLinks.Count -ge 999 -or -not $SeenLinks.Add($uri)) {
        throw 'Purview Graph continuation repeated a link or exceeded the page limit.'
    }

    return $uri
}
