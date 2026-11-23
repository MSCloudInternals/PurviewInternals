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

    It 'reports only the failed validation stage and restores active state on failed reconnect' {
        InModuleScope PurviewInternals {
            $previousSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $previousConnection = [pscustomobject]@{ Source = 'synthetic prior connection' }
            $previousHeaders = @{ marker = 'prior headers' }
            $previousCache = @{ marker = 'prior cache' }
            $script:purviewPortalSession = $previousSession
            $script:purviewPortalConnection = $previousConnection
            $script:purviewPortalHeaders = $previousHeaders
            $script:purviewAccessTokenCache = $previousCache

            Mock Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'fixture' } }
            Mock Invoke-WebRequest {
                Write-Debug 'private-wire-marker'
                throw 'private-validation-detail-marker'
            }

            $candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $emitted = [System.Collections.Generic.List[object]]::new()
            try {
                Connect-PurviewPortal -WebSession $candidate -Debug -ErrorAction SilentlyContinue 5>&1 |
                    ForEach-Object { $emitted.Add($_) }
            }
            catch {
                $emitted.Add($_)
            }

            ($emitted -join ' ') | Should -Not -Match 'private-(wire|validation-detail)-marker'
            $failure = $emitted[$emitted.Count - 1]
            $failure.FullyQualifiedErrorId.Split(',')[0] | Should -Be 'PurviewConnectionValidationFailed'
            $failure.Exception.Message | Should -Match 'CachedRoles'
            $failure.Exception.Message | Should -Not -Match 'private-validation-detail-marker'
            $failure.TargetObject | Should -BeNullOrEmpty
            [object]::ReferenceEquals($script:purviewPortalSession, $previousSession) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewPortalConnection, $previousConnection) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewPortalHeaders, $previousHeaders) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewAccessTokenCache, $previousCache) | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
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
