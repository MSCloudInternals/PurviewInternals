Describe 'Invoke-PurviewProxyRequest' {
    It 'handles the XSRF header for <Scenario>' -ForEach @(
        @{ Scenario = 'an encoded cookie'; Cookie = 'fake%3Atoken'; RequestHeaders = @{}; Expected = 'fake:token'; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'a mixed-case caller override'; Cookie = 'fake%3Atoken'; RequestHeaders = @{ 'X-XSRF-Token' = 'override' }; Expected = 'override'; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'a session without a cookie'; Cookie = $null; RequestHeaders = @{}; Expected = $null; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'a non-Purview origin'; Cookie = 'fake%3Atoken'; RequestHeaders = @{}; Expected = $null; Path = 'https://example.invalid/apiproxy/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'an encoded space'; Cookie = '%20'; RequestHeaders = @{}; Expected = $null; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'invalid percent encoding'; Cookie = 'bad%ZZ'; RequestHeaders = @{}; Expected = $null; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'encoded CRLF'; Cookie = 'a%0D%0Ab'; RequestHeaders = @{}; Expected = $null; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'encoded NUL'; Cookie = 'a%00b'; RequestHeaders = @{}; Expected = $null; Path = '/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'a preconfigured foreign-origin header'; DefaultHeader = 'synthetic-private'; RequestHeaders = @{}; Expected = $null; Path = 'https://example.invalid/apiproxy/di/find/DlpCompliancePolicy' }
        @{ Scenario = 'a URI with user information'; DefaultHeader = 'synthetic-private'; RequestHeaders = @{ 'x-xsrf-token' = 'caller-private' }; Expected = $null; Path = 'https://name@purview.microsoft.com/apiproxy/di/find/DlpCompliancePolicy' }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Cookie = $Cookie; RequestHeaders = $RequestHeaders; Expected = $Expected; Path = $Path; DefaultHeader = $DefaultHeader
        } {
            param($Cookie, $RequestHeaders, $Expected, $Path, $DefaultHeader)

            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $session.MaximumRedirection = 5
                if ($Cookie) {
                    $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', $Cookie, '/', 'purview.microsoft.com'))
                }
                if ($DefaultHeader) {
                    $session.Headers['X-XSRF-TOKEN'] = $DefaultHeader
                }
                Mock Invoke-WebRequest {
                    $WebSession.Headers.ContainsKey('X-XSRF-TOKEN') | Should -BeFalse
                    if ($Headers['x-xsrf-token'] -eq 'fake:token') {
                        $WebSession.MaximumRedirection = $MaximumRedirection
                    }
                    [pscustomobject]@{ Headers = $Headers; MaximumRedirection = $MaximumRedirection; Session = $WebSession }
                }

                $dispatch = Invoke-PurviewProxyRequest -Path $Path -WebSession $session -Headers $RequestHeaders -RawResponse

                $dispatch.Headers.ContainsKey('x-xsrf-token') | Should -Be ($null -ne $Expected)
                $dispatch.Headers['x-xsrf-token'] | Should -BeExactly $Expected
                if ($Expected -eq 'fake:token') {
                    $dispatch.MaximumRedirection | Should -Be 0
                }
                [object]::ReferenceEquals($dispatch.Session, $session) | Should -BeTrue
                $session.MaximumRedirection | Should -Be 5
                if ($DefaultHeader) {
                    $session.Headers['X-XSRF-TOKEN'] | Should -BeExactly $DefaultHeader
                }
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            }
            finally {
                $session.Dispose()
            }
        }
    }

    It 'sends Activity Explorer JSON as text/plain with a decoded XSRF header and one tenant selector' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
                Mock Invoke-WebRequest {
                    [pscustomobject]@{
                        StatusCode  = 200
                        Uri         = $Uri
                        ContentType = $ContentType
                        Body        = $Body
                        Headers     = $Headers
                    }
                }

                $path = '/apiproxy/di/search/LabelAnalyticsActivityData?tenantid=synthetic&StoreType=DataInsightsKusto'
                $bodyJson = '{"PageSize":5,"WaterMark":"opaque+cursor/="}'
                $dispatch = Invoke-PurviewProxyRequest -Path $path -TenantId 'synthetic' -Method Post -WebSession $session -Body $bodyJson -ContentType 'text/plain' -RawResponse

                $dispatch.Uri | Should -BeExactly "https://purview.microsoft.com$path"
                $dispatch.ContentType | Should -BeExactly 'text/plain'
                $dispatch.Body | Should -BeExactly $bodyJson
                $dispatch.Headers['x-xsrf-token'] | Should -BeExactly 'fake:token'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            }
            finally {
                $session.Dispose()
            }
        }
    }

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
