Describe 'Invoke-PurviewPortalRequest' {
    It 'adds request id, client package version, and XSRF headers when the session has them' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('xsrf-value'), '/', 'purview.microsoft.com')))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }
            $script:purviewPortalHeaders = @{}

            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' -and
                $Headers['x-xsrf-token'] -eq 'xsrf-value' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
                $Headers['request-id'] -match '^\|[0-9a-f]{32}\.[0-9a-f]{32}$'
            }

            $response = Invoke-PurviewPortalRequest -Path '/api/Auth/getSpaAuthCode'

            $response.status | Should -Be 'ok'
            Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly
            Assert-MockCalled Update-PurviewConnectionSettings -Times 0 -Exactly
        }
    }
}
