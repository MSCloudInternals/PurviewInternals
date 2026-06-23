Describe 'Get-PurviewReceivedShare' {
    It 'returns normalized received share records from the service-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id         = '/providers/Microsoft.Purview/receivedShares/share-one'
                            name       = 'share-one'
                            type       = 'Microsoft.Purview/receivedShares'
                            properties = [pscustomobject]@{
                                status    = 'Attached'
                                createdAt = '2026-05-31T06:59:28Z'
                            }
                        }
                    )
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewReceivedShare' -and
                $Headers.Referer -eq 'https://datashare.prod.ext.web.purview.azure.com/'
            }

            $result = Get-PurviewReceivedShare
            $result.Count | Should -Be 1
            $result[0].Id | Should -Be '/providers/Microsoft.Purview/receivedShares/share-one'
            $result[0].Name | Should -Be 'share-one'
            $result[0].Status | Should -Be 'Attached'
            $result[0].CreatedAt | Should -Be '2026-05-31T06:59:28Z'
        }
    }

    It 'filters received shares by wildcard name' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ name = 'alpha-share' },
                        [pscustomobject]@{ name = 'beta-share' }
                    )
                }
            }

            $result = Get-PurviewReceivedShare -Name 'alpha*'
            $result.Count | Should -Be 1
            $result[0].Name | Should -Be 'alpha-share'
        }
    }

    It 'returns an empty array when the tenant has no detached received shares' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @()
                }
            }

            $result = Get-PurviewReceivedShare
            @($result).Count | Should -Be 0
        }
    }
}
