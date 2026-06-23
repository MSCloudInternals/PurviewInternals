Describe 'Update-PurviewConnectionSettings' {
    It 'refreshes client package version from the Purview home page content' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                Username             = 'user@contoso.com'
                ClientVersion        = '1.0.1000.0'
                ClientPackageVersion = '1.1.100.0'
                RefreshedAt          = Get-Date
                SupportsProxyTenantInjection = $true
            }
            $script:purviewPortalHeaders = @{}

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = @'
<html>
<script src="/scc-runtime/1.1.999.1/runtime.js"></script>
<script>window.__boot = {"client-version":"1.0.9999.1"};</script>
</html>
'@
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $result = Update-PurviewConnectionSettings

            $result.ClientVersion | Should -Be '1.0.9999.1'
            $result.ClientPackageVersion | Should -Be '1.1.999.1'
            $script:purviewPortalHeaders['client-version'] | Should -Be '1.0.9999.1'
        }
    }
}
