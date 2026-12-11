Describe 'Invoke-PurviewProxyRequest' {
    It 'merges DI proxy tenant selectors for <Scenario>' -ForEach @(
        @{ Scenario = 'explicit tenant'; Options = @{ TenantId = 'synthetic-B' }; QueryTenant = 'synthetic-B'; TenantHeader = 'synthetic-B'; XTid = 'synthetic-B' }
        @{ Scenario = 'omitted tenant'; Options = @{}; QueryTenant = 'synthetic-A'; TenantHeader = 'synthetic-A'; XTid = 'synthetic-A' }
        @{ Scenario = 'caller tenantid'; Options = @{ TenantId = 'synthetic-B'; Headers = @{ TenantId = 'synthetic-caller' } }; QueryTenant = 'synthetic-B'; TenantHeader = 'synthetic-caller'; XTid = 'synthetic-B' }
        @{ Scenario = 'caller x-tid'; Options = @{ TenantId = 'synthetic-B'; Headers = @{ 'X-Tid' = 'synthetic-caller' } }; QueryTenant = 'synthetic-B'; TenantHeader = 'synthetic-B'; XTid = 'synthetic-caller' }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Options = $Options
            QueryTenant = $QueryTenant
            TenantHeader = $TenantHeader
            XTid = $XTid
        } {
            param($Options, $QueryTenant, $TenantHeader, $XTid)

            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-A' }
            $script:purviewPortalHeaders = @{
                tenantid       = 'synthetic-A'
                'x-tid'        = 'synthetic-A'
                'x-clientpage' = 'synthetic-page'
            }

            Mock Invoke-WebRequest {
                [pscustomobject]@{ Uri = $Uri; Headers = $Headers }
            }

            $dispatch = Invoke-PurviewProxyRequest -Path '/di/find/PolicyConfig?limit=1' -SkipConnectionRefresh -RawResponse @Options

            $dispatch.Uri | Should -BeExactly "https://purview.microsoft.com/apiproxy/di/find/PolicyConfig?limit=1&tenantid=$QueryTenant"
            $dispatch.Headers['tenantid'] | Should -Be $TenantHeader
            $dispatch.Headers['x-tid'] | Should -Be $XTid
            $dispatch.Headers['x-clientpage'] | Should -Be 'synthetic-page'
            $script:purviewPortalHeaders['tenantid'] | Should -Be 'synthetic-A'
            $script:purviewPortalHeaders['x-tid'] | Should -Be 'synthetic-A'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }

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
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }
}
