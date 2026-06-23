Describe 'Get-PurviewCatalogOverview' {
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
                $Name -eq 'GetPurviewCatalogOverview' -and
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
