function Get-PurviewDiscoveryRoute {
    <#
    .SYNOPSIS
    Lists route definitions from the Purview discovery registry.

    .PARAMETER StableOnly
    Includes routes marked stable in the registry. This classification describes
    route evidence. Check the workload documentation for public cmdlet qualification.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [ValidateSet('All', 'Portal', 'Proxy', 'Service')]
        [string]$Surface = 'All',

        [string]$Family,

        [switch]$StableOnly
    )

    # Registry JSON contains custom objects, arrays, and scalar values.
    function Copy-DiscoveryValue {
        param($Value)

        if ($Value -is [pscustomobject]) {
            $copy = $Value.PSObject.Copy()
            foreach ($property in $copy.PSObject.Properties) {
                $property.Value = Copy-DiscoveryValue -Value $property.Value
            }
            return $copy
        }

        if ($Value -is [array]) {
            $copy = $Value.Clone()
            for ($index = 0; $index -lt $copy.Length; $index++) {
                $copy[$index] = Copy-DiscoveryValue -Value $copy[$index]
            }
            return ,$copy
        }

        return $Value
    }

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
        Copy-DiscoveryValue -Value $route
    }
}
