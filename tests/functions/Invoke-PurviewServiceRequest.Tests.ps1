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
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }

    It 'rejects a missing or blank access token before sending a request' -TestCases @(
        @{ Token = $null }
        @{ Token = '' }
        @{ Token = '   ' }
    ) {
        param($Token)

        InModuleScope PurviewInternals -Parameters @{ Token = $Token } {
            Mock Get-PurviewAccessToken { [pscustomobject]@{ AccessToken = $Token } }
            Mock Invoke-WebRequest {}

            { Invoke-PurviewServiceRequest -Path '/account' } | Should -Throw '*access token*'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'does not expose token-bearing HTTP error details' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAccessToken { [pscustomobject]@{ AccessToken = 'synthetic-service-token' } }
            Mock Invoke-WebRequest { throw 'request failed: synthetic-service-token' }

            $failure = { Invoke-PurviewServiceRequest -Path '/account' } | Should -Throw '*Purview service request failed*' -PassThru
            $failure.Exception.Message | Should -Not -Match 'synthetic-service-token'
        }
    }

    It 'reports an HTTP status without including upstream error details' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAccessToken { [pscustomobject]@{ AccessToken = 'synthetic-service-token' } }
            Mock Invoke-WebRequest {
                $exception = [System.Exception]::new('synthetic-service-token')
                $exception | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{
                    StatusCode = [System.Net.HttpStatusCode]::Forbidden
                })
                throw $exception
            }

            $failure = { Invoke-PurviewServiceRequest -Path '/account' } | Should -Throw '*HTTP 403*' -PassThru
            $failure.Exception.Message | Should -Not -Match 'synthetic-service-token'
        }
    }
}
