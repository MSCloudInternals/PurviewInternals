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
            ($global:Error | ForEach-Object { $_.Exception.Message }) -match 'synthetic-service-token' | Should -BeNullOrEmpty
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
            ($global:Error | ForEach-Object { $_.Exception.Message }) -match 'synthetic-service-token' | Should -BeNullOrEmpty
        }
    }
}

Describe 'Service connection replacement' {
    InModuleScope PurviewInternals {
        BeforeEach {
            Mock Get-PurviewAccessToken { [pscustomobject]@{ AccessToken = 'synthetic' } }
            Mock Invoke-WebRequest { throw 'Unexpected dispatch.' }
        }

        It 'rejects replacement while decoding a service response' {
            $original = $script:purviewConnectionRevision
            try {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
                }
                Mock ConvertFrom-Json {
                    $script:purviewConnectionRevision = [object]::new()
                    [pscustomobject]@{}
                }
                { Invoke-PurviewServiceRequest -Path account } |
                    Should -Throw -ErrorId 'PurviewPortalConnectionChanged*' -ExpectedMessage '*already attempted*'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
            finally { $script:purviewConnectionRevision = $original }
        }

        It 'preserves the text fallback without retaining the parser error' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = 'unparsed' }
            }
            Mock ConvertFrom-Json { throw 'private-parser-fixture' }
            Invoke-PurviewServiceRequest -Path account | Should -BeExactly 'unparsed'
            ($global:Error | ForEach-Object { $_.Exception.Message }) -match 'private-parser-fixture' | Should -BeNullOrEmpty
        }

        It 'does not dispatch after a replacement during token acquisition' {
            $original = $script:purviewConnectionRevision
            try {
                Mock Get-PurviewAccessToken {
                    $script:purviewConnectionRevision = [object]::new()
                    [pscustomobject]@{ AccessToken = 'synthetic' }
                }
                { Get-PurviewCatalogOverview } | Should -Throw -ErrorId 'PurviewPortalConnectionChanged*' -ExpectedMessage '*Review the change*'
                Should -Invoke Invoke-WebRequest -Exactly -Times 0
            }
            finally { $script:purviewConnectionRevision = $original }
        }

        It 'rejects a replacement during <Mode> without retrying' -ForEach @(
            @{ Mode = 'catalog' }
            @{ Mode = 'raw' }
            @{ Mode = 'failure' }
        ) {
            $original = $script:purviewConnectionRevision
            try {
                Mock Invoke-WebRequest {
                    $script:purviewConnectionRevision = [object]::new()
                    if ($Mode -eq 'failure') { throw 'private-service-drift' }
                    [pscustomobject]@{
                        StatusCode = 200
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"value":[],"@search.count":0,"@search.count.approximate":false}'
                    }
                }
                {
                    if ($Mode -eq 'raw') { Invoke-PurviewServiceRequest -Path account -RawResponse }
                    else { Get-PurviewCatalogOverview }
                } | Should -Throw -ErrorId 'PurviewPortalConnectionChanged*' -ExpectedMessage '*already attempted*'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
                ($global:Error | Out-String) | Should -Not -Match 'private-service-drift'
            }
            finally { $script:purviewConnectionRevision = $original }
        }
    }
}
