Describe 'Test-PurviewConnectionRefreshRequired' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }
        }
    }

    It 'returns false when the shared connection already has the required replay state' {
        InModuleScope PurviewInternals {
            Test-PurviewConnectionRefreshRequired | Should -BeFalse
        }
    }

    It 'returns true when the shared connection is missing tenant metadata' {
        InModuleScope PurviewInternals {
            $script:purviewPortalConnection.TenantId = $null

            Test-PurviewConnectionRefreshRequired | Should -BeTrue
        }
    }

    It 'returns true when the portal session no longer has sccauth' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession

            Test-PurviewConnectionRefreshRequired | Should -BeTrue
        }
    }
}
