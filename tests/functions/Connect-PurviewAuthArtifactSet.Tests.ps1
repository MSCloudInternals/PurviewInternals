Describe 'Connect-PurviewAuthArtifactSet' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = $null
            $script:purviewPortalHeaders = $null
            $script:purviewPortalConnection = $null
        }
    }

    It 'reuses the browser cookie jar when it already contains a Purview session' {
        InModuleScope PurviewInternals {
            $tenantId = '11111111-1111-1111-1111-111111111111'
            $cookies = @(
                [pscustomobject]@{
                    name     = 'sccauth'
                    value    = 'browser-scc-cookie'
                    domain   = '.purview.microsoft.com'
                    path     = '/'
                    secure   = $true
                    httpOnly = $true
                }
                [pscustomobject]@{
                    name     = 'XSRF-TOKEN'
                    value    = [uri]::EscapeDataString('browser-xsrf-value')
                    domain   = '.purview.microsoft.com'
                    path     = '/'
                    secure   = $true
                    httpOnly = $false
                }
            )

            $connection = Connect-PurviewAuthArtifactSet -SccAuthCookieValue 'browser-scc-cookie' -Cookies $cookies -TenantId $tenantId -SkipValidation

            $connection.Source | Should -Be 'BrowserCookies'
            $connection.BrowserProfilePath | Should -BeNullOrEmpty
            (Find-PurviewSessionCookie -WebSession $script:purviewPortalSession -Name 'sccauth' -EnsurePurviewHost).Value | Should -Be 'browser-scc-cookie'
            [uri]::UnescapeDataString([string](Find-PurviewSessionCookie -WebSession $script:purviewPortalSession -Name 'XSRF-TOKEN' -EnsurePurviewHost).Value) | Should -Be 'browser-xsrf-value'
        }
    }

    It 'bootstraps the Purview portal session from browser ESTS cookies when needed' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'bootstrap-scc-cookie', '/', 'purview.microsoft.com')))
                $WebSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('bootstrap-xsrf-value'), '/', 'purview.microsoft.com')))
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/html' }
                    Content    = '<html></html>'
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $connection = Connect-PurviewAuthArtifactSet -EstsAuthCookieValue 'browser-ests-cookie' -Cookies @(
                [pscustomobject]@{
                    name     = 'ESTSAUTHPERSISTENT'
                    value    = 'browser-ests-cookie'
                    domain   = '.login.microsoftonline.com'
                    path     = '/'
                    secure   = $true
                    httpOnly = $true
                }
            ) -SkipValidation

            $connection.Source | Should -Be 'BrowserEstsCookie'
            (Find-PurviewSessionCookie -WebSession $script:purviewPortalSession -Name 'sccauth' -EnsurePurviewHost).Value | Should -Be 'bootstrap-scc-cookie'
            [uri]::UnescapeDataString([string](Find-PurviewSessionCookie -WebSession $script:purviewPortalSession -Name 'XSRF-TOKEN' -EnsurePurviewHost).Value) | Should -Be 'bootstrap-xsrf-value'
        }
    }
}
