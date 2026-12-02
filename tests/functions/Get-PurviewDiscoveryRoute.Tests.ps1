Describe 'Get-PurviewDiscoveryRoute' {
    It 'isolates subsequent discovery and dispatch from changes to returned routes' {
        InModuleScope PurviewInternals {
            $registryCopy = Join-Path $TestDrive 'discovery-registry.json'
            Copy-Item -LiteralPath (Get-PurviewSurfaceRegistryPath) -Destination $registryCopy
            Mock Get-PurviewSurfaceRegistryPath { Join-Path $TestDrive 'discovery-registry.json' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{ Path = $Path; Method = $Method; Body = $Body }
            }

            $routeName = 'GetPurviewCatalogOverview'
            $route = Get-PurviewDiscoveryRoute -Surface Service -Family catalog -StableOnly |
                Where-Object name -eq $routeName
            $originalRouteJson = ConvertTo-Json -InputObject $route -Depth 100 -Compress
            $originalBodyJson = ConvertTo-Json -InputObject $route.body -Depth 100 -Compress
            $originalPath = $route.path

            $route.path = '/local-mutation'
            $route.body.facets[0].sort.count = 'asc'
            $route.body.facets[1] = $null

            $dispatched = Invoke-PurviewRegisteredRoute -Name $routeName -TenantId '11111111-1111-1111-1111-111111111111'
            $next = Get-PurviewDiscoveryRoute | Where-Object name -eq $routeName

            $dispatched.Path | Should -BeExactly $originalPath
            $dispatched.Method | Should -BeExactly 'POST'
            (ConvertTo-Json -InputObject $dispatched.Body -Depth 100 -Compress) | Should -BeExactly $originalBodyJson
            (ConvertTo-Json -InputObject $next -Depth 100 -Compress) | Should -BeExactly $originalRouteJson
        }
    }
}
