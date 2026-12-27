function Get-PurviewDiscoveryRoute {
    <#
    .SYNOPSIS
    Lists route definitions from the Purview discovery registry.

    .PARAMETER StableOnly
    Includes routes marked stable in the registry. This classification describes
    route evidence. Check the workload documentation for public cmdlet qualification.

    .EXAMPLE
    Get-PurviewDiscoveryRoute -StableOnly

    Lists stable routes in the packaged registry. This local lookup needs no portal connection.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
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

    foreach ($route in $routes) {
        Copy-PurviewJsonValue -Value $route
    }
}
