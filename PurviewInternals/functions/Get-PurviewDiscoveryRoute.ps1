function Get-PurviewDiscoveryRoute {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [ValidateSet('All', 'Portal', 'Proxy', 'Service')]
        [string]$Surface = 'All',

        [string]$Family,

        [switch]$StableOnly
    )

    $registry = Get-PurviewSurfaceRegistryData
    $routes = @($registry.routes)

    if ($Surface -ne 'All') {
        $routes = @($routes | Where-Object surface -eq $Surface)
    }
    if ($Family) {
        $routes = @($routes | Where-Object family -eq $Family)
    }
    if ($StableOnly) {
        $routes = @($routes | Where-Object stable)
    }

    return $routes
}
