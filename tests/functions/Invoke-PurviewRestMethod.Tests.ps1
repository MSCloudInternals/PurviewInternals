Describe 'Invoke-PurviewRestMethod' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = $null
            $script:purviewPortalHeaders = $null
            $script:purviewPortalConnection = $null
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/html' }
                    Content    = '<html></html>'
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
        }

        Set-PurviewConnectionSettings -SccAuth 'cookie-value' -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation | Out-Null
    }

    It 'routes same-origin paths to the portal dispatcher' {
        InModuleScope PurviewInternals {
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/plain' }
                    Content    = ''
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' }

            $response = Invoke-PurviewRestMethod -Path '/api/Auth/getSpaAuthCode'
            $response | Should -Be ''
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' }
        }
    }

    It 'injects tenantid for DI proxy requests' {
        InModuleScope PurviewInternals {
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"value":[]}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliancePolicy?tenantid=11111111-1111-1111-1111-111111111111' -and
                $Headers['tenantid'] -eq '11111111-1111-1111-1111-111111111111'
            }

            $response = Invoke-PurviewRestMethod -Path '/di/find/DlpCompliancePolicy' -Surface Proxy
            @($response.value).Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliancePolicy?tenantid=11111111-1111-1111-1111-111111111111'
            }
        }
    }

    It 'routes catalog service paths to the service dispatcher before the generic portal api heuristic' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    entityDefs = @()
                }
            } -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            }

            $response = Invoke-PurviewRestMethod -Path '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            @($response.entityDefs).Count | Should -Be 0
            Should -Invoke Invoke-PurviewServiceRequest -Times 1 -Exactly -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            }
        }
    }
}

Describe 'Invoke-PurviewRestMethod surface selection' {
    BeforeDiscovery {
        $stableServiceRoutes = @(
            Get-PurviewDiscoveryRoute -Surface Service -StableOnly |
                Where-Object { $_.path.StartsWith('/') } |
                ForEach-Object { @{ Name = $_.name; Path = $_.path; Method = $_.method } }
        )
    }

    BeforeEach {
        Mock Invoke-PurviewServiceRequest { 'Service' } -ModuleName PurviewInternals
        Mock Invoke-PurviewProxyRequest { 'Proxy' } -ModuleName PurviewInternals
        Mock Invoke-PurviewPortalRequest { 'Portal' } -ModuleName PurviewInternals
    }

    It 'routes stable registered Service path <Name> to Service in Auto' -ForEach $stableServiceRoutes {
        $expectedPath = $Path
        $expectedMethod = $Method
        Invoke-PurviewRestMethod -Path $expectedPath -Method $expectedMethod -Surface Auto | Should -Be 'Service'
        Should -Invoke Invoke-PurviewServiceRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Path -eq $expectedPath -and $Method -eq $expectedMethod
        }
    }

    It 'routes <Path> with <Surface> to <Dispatcher>' -TestCases @(
        @{ Path = '/share/receivedShares/detached'; Surface = 'Auto'; Dispatcher = 'Service' }
        @{ Path = '/share/receivedShares'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detachedOther'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached/other'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/other'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached'; Surface = 'Proxy'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached'; Surface = 'Portal'; Dispatcher = 'Portal' }
        @{ Path = '/share/other'; Surface = 'Service'; Dispatcher = 'Service' }
    ) {
        Invoke-PurviewRestMethod -Path $Path -Surface $Surface | Should -Be $Dispatcher
    }

    It 'selects Service for an absolute Path with explicit HTTPS port before the portal heuristic' {
        $target = 'https://api.purview-service.microsoft.com:443/catalog/api/search/query'
        Invoke-PurviewRestMethod -Path $target | Should -Be 'Service'
        Should -Invoke Invoke-PurviewServiceRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Path -ceq $target
        }
        Should -Invoke Invoke-PurviewPortalRequest -ModuleName PurviewInternals -Exactly -Times 0
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'routes absolute URI <Uri> to <Dispatcher> in Auto' -TestCases @(
        @{ Uri = 'https://API.purview-service.microsoft.com:443/account'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com:443?name=test'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com/share/receivedShares/detached'; Dispatcher = 'Service' }
        @{ Uri = 'https://purview.microsoft.com/share/receivedShares/detached'; Dispatcher = 'Proxy' }
        @{ Uri = 'https://purview.microsoft.com/api/Auth/getSpaAuthCode'; Dispatcher = 'Portal' }
    ) {
        Invoke-PurviewRestMethod -Uri $Uri -Surface Auto | Should -Be $Dispatcher
    }
}
