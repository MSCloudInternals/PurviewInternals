Describe 'Invoke-PurviewPageRequest' {
    It 'sends the supplied page headers without adding proxy defaults and parses JSON responses' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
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
                $Uri -eq 'https://purview.microsoft.com/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -and
                $Headers['x-clientpage'] -eq 'licenseUsage@cbill' -and
                -not $Headers.ContainsKey('tenantid')
            }

            $response = Invoke-PurviewPageRequest -Method Get -Path '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -Headers @{
                'x-clientpage' = 'licenseUsage@cbill'
            }

            $response.status | Should -Be 'ok'
            Assert-MockCalled Invoke-WebRequest -Times 1 -Exactly
            Assert-MockCalled Update-PurviewConnectionSettings -Times 0 -Exactly
        }
    }
}
