function Get-PurviewRegisteredRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $registry = Get-PurviewSurfaceRegistryData
    $routeMatches = @($registry.routes | Where-Object name -eq $Name)

    if ($routeMatches.Count -eq 0) {
        throw "Purview route '$Name' was not found in the surface registry."
    }

    if ($routeMatches.Count -gt 1) {
        throw "Purview route '$Name' is defined more than once in the surface registry."
    }

    return $routeMatches[0]
}
