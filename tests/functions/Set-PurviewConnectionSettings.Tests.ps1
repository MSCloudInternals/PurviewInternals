Describe 'Set-PurviewConnectionSettings' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = $null
            $script:purviewPortalHeaders = $null
            $script:purviewPortalConnection = $null
        }
    }

    It 'creates a reusable connection from an sccauth cookie without validation' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('xsrf-value'), '/', 'purview.microsoft.com')))
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/html' }
                    Content    = '<html></html>'
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $tenantId = '11111111-1111-1111-1111-111111111111'
            $connection = Set-PurviewConnectionSettings -SccAuth 'cookie-value' -TenantId $tenantId -SkipValidation

            $connection.PortalHost | Should -Be 'purview.microsoft.com'
            $connection.TenantId | Should -Be $tenantId
            $connection.ClientVersion | Should -Be '1.0.2774.1'
            $connection.Validated | Should -BeFalse
            (Get-PurviewConnection).TenantId | Should -Be $tenantId
            [uri]::UnescapeDataString([string]$script:purviewPortalSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Value) | Should -Be 'xsrf-value'
        }
    }

    It 'reuses a supplied web session' {
        InModuleScope PurviewInternals {
            $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $session.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $session.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('xsrf-value'), '/', 'purview.microsoft.com')))

            $connection = Connect-PurviewPortal -WebSession $session -SkipValidation
            $connection.Source | Should -Be 'WebSession'
        }
    }
}
