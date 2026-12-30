Describe 'Get-PurviewCatalogOverview' {
    It 'preserves <Count> catalog hits through service decoding' -ForEach @(
        @{ Count = 0; Json = '{"value":[]}' }
        @{ Count = 1; Json = '{"value":[{"id":"a"}]}' }
        @{ Count = 2; Json = '{"value":[{"id":"a"},{"id":"b"}]}' }
    ) {
        Mock Get-PurviewAccessToken -ModuleName PurviewInternals { @{ AccessToken = 'synthetic' } }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Json }
        }
        $result = Get-PurviewCatalogOverview
        $result.ReturnedCount | Should -Be $Count
        $result.Results | Should -HaveCount $Count
        ConvertTo-Json -InputObject $result.Raw -Compress | Should -BeExactly $Json
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'returns the catalog facet summary from the overview search route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    '@search.count'             = 16
                    '@search.count.approximate' = $true
                    '@search.facets'            = [pscustomobject]@{
                        assetType = @(
                            [pscustomobject]@{
                                value = 'Azure Blob Storage'
                            }
                        )
                    }
                    value                       = @()
                    continuousToken             = 'catalog-overview-token'
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewCatalogOverview' -and $PreserveJsonArray -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                $Headers.Referer -eq 'https://catalog.prod.ext.web.purview.azure.com/' -and
                $Headers['x-ms-useragent'] -eq 'Purview'
            }

            $result = Get-PurviewCatalogOverview -TenantId '11111111-1111-1111-1111-111111111111'
            $result.TotalCount | Should -Be 16
            $result.CountApproximate | Should -BeTrue
            $result.ReturnedCount | Should -Be 0
            $result.ContinuationToken | Should -Be 'catalog-overview-token'
            $result.Facets.assetType[0].value | Should -Be 'Azure Blob Storage'
        }
    }
}
