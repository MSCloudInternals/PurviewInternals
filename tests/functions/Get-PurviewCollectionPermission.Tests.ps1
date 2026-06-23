Describe 'Get-PurviewCollectionPermission' {
    It 'returns allowed actions for the requested collection IDs' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path        = '/api/gateway/collections/actions/me'
                    contentType = 'application/json'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewCollectionPermission' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    root = @(
                        'Microsoft.Compliance/PurviewMetadata/Read',
                        'Microsoft.Purview/accounts/data/read'
                    )
                }
            } -ParameterFilter {
                $Path -eq '/api/gateway/collections/actions/me' -and
                $Method -eq 'Post' -and
                $ContentType -eq 'application/json' -and
                $Headers.Referer -eq 'https://hub.prod.ext.web.purview.azure.com/' -and
                $Body.Count -eq 1 -and
                $Body[0] -eq 'root'
            }

            $result = Get-PurviewCollectionPermission -TenantId '11111111-1111-1111-1111-111111111111'
            $result.CollectionId | Should -Be @('root', 'root')
            $result.Action | Should -Be @(
                'Microsoft.Compliance/PurviewMetadata/Read',
                'Microsoft.Purview/accounts/data/read'
            )
        }
    }

    It 'filters the returned collection actions by wildcard' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path        = '/api/gateway/collections/actions/me'
                    contentType = 'application/json'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewCollectionPermission' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    root = @(
                        'Microsoft.Compliance/PurviewMetadata/Read',
                        'Microsoft.Purview/accounts/data/read'
                    )
                }
            }

            $result = Get-PurviewCollectionPermission -Action 'Microsoft.Purview/*'
            $result.Count | Should -Be 1
            $result[0].Action | Should -Be 'Microsoft.Purview/accounts/data/read'
        }
    }
}
