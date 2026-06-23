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
            Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' }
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
            Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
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
            Assert-MockCalled Invoke-PurviewServiceRequest -Times 1 -Exactly -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            }
        }
    }
}
