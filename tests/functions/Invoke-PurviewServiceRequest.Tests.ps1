Describe 'Invoke-PurviewServiceRequest' {
    It 'adds bearer authorization and service headers without forwarding a web session' {
        InModuleScope PurviewInternals {
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId = '11111111-1111-1111-1111-111111111111'
            }

            Mock Get-PurviewAccessToken {
                [pscustomobject]@{
                    AccessToken = 'token-value'
                }
            } -ParameterFilter {
                $Resource -eq 'https://api.purview-service.microsoft.com/' -and
                $ServiceType -eq '73c2949e-da2d-457a-9607-fcc665198967'
            }

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = '{"name":"purview-account"}'
                    Headers = @{
                        'Content-Type' = 'application/json'
                    }
                }
            } -ParameterFilter {
                $Uri -eq 'https://api.purview-service.microsoft.com/account?api-version=2019-11-01-preview' -and
                $Method -eq 'Get' -and
                $Headers.Authorization -eq 'Bearer token-value' -and
                $Headers['x-ms-client-name'] -eq 'PurviewPortal' -and
                $Headers['x-servicetype'] -eq '73c2949e-da2d-457a-9607-fcc665198967' -and
                $Headers['x-tid'] -eq '11111111-1111-1111-1111-111111111111' -and
                -not $PSBoundParameters.ContainsKey('WebSession')
            }

            $result = Invoke-PurviewServiceRequest -Path '/account?api-version=2019-11-01-preview'
            $result.name | Should -Be 'purview-account'
        }
    }
}
