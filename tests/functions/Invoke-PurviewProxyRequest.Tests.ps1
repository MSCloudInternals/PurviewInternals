Describe 'Invoke-PurviewProxyRequest' {
    It 'accepts an absolute apiproxy URL from the Path parameter' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalHeaders = @{}
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId       = '11111111-1111-1111-1111-111111111111'
                ClientVersion  = '1.0.2774.1'
                ConnectedAt    = Get-Date
                RefreshedAt    = Get-Date
            }

            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/di/find/PolicyConfig?tenantid=11111111-1111-1111-1111-111111111111'
            }

            $response = Invoke-PurviewProxyRequest -Path 'https://purview.microsoft.com/apiproxy/di/find/PolicyConfig'

            $response.status | Should -Be 'ok'
            Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly
        }
    }
}
