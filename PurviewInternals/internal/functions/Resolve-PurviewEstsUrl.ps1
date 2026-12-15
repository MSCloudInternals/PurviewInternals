function Resolve-PurviewEstsUrl {
    <#
    .SYNOPSIS
        Resolves a relative ESTS URL into an absolute login.microsoftonline.com URL.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Url
    )

    if ($Url -match '^https?://') {
        return $Url
    }

    return "https://login.microsoftonline.com$Url"
}
