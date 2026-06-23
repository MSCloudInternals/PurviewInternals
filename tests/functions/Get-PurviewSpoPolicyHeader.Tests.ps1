Describe 'Get-PurviewSpoPolicyHeader' {
    It 'builds the required SPO policy headers from the current portal session' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('xsrf-value'), '/', 'purview.microsoft.com')))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }

            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }

            $headers = Get-PurviewSpoPolicyHeader -RefererPath '/settings/application-settings/recordsmanagement'
            $headers['x-xsrf-token'] | Should -Be 'xsrf-value'
            $headers['x-clientpage'] | Should -Be 'settings_appview@scc-runtime'
            $headers['x-clientpkgversion'] | Should -Be '1.1.722.14'
            $headers['request-context'] | Should -Be 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1'
            $headers['x-tid'] | Should -Be '11111111-1111-1111-1111-111111111111'
            $headers.Referer | Should -Be 'https://purview.microsoft.com/settings/application-settings/recordsmanagement'
            $headers['request-id'] | Should -Match '^\|[0-9a-f]{32}\.[0-9a-f]{32}$'
        }
    }
}
