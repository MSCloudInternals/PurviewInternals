function Get-PurviewConnection {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    return $script:purviewPortalConnection
}
