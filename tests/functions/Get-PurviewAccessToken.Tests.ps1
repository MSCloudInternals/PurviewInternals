Describe 'Get-PurviewAccessToken cache sign-in binding' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $null = Disconnect-PurviewPortal
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:fixtureBrokerCookieUri = [uri]'https://purview.microsoft.com/api/Auth/getToken'
            $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-cookie-a', '/api/Auth', 'purview.microsoft.com'))
            Mock Invoke-WebRequest { throw 'Unexpected synthetic transport call.' }
            Mock Invoke-PurviewPortalRequest {
                [pscustomobject]@{ Token = 'synthetic-broker-token'; NotAfter = 3600 }
            }
            Mock Get-PurviewJwtTokenDetail {
                [pscustomobject]@{ ExpiresOnUtc = [datetime]::UtcNow.AddHours(1) }
            }
        }
    }

    AfterEach {
        $null = Disconnect-PurviewPortal
    }

    It 'misses after the broker cookie is <Change>' -ForEach @(
        @{ Change = 'replaced' }
        @{ Change = 'expired' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Change = $Change } {
            param($Change)

            $null = Get-PurviewAccessToken -Resource 'https://example.test/'
            $cookie = $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth']
            if ($Change -eq 'replaced') {
                $cookie.Value = 'fixture-cookie-b'
            }
            else {
                $cookie.Expired = $true
            }
            $null = Get-PurviewAccessToken -Resource 'https://example.test/'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 2
            if ($Change -eq 'expired') {
                $null = Get-PurviewAccessToken -Resource 'https://example.test/'
                Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 3
            }
        }
    }

    It 'does not cache a token when the broker cookie changes during issuance' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewPortalRequest {
                $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth'].Value = 'fixture-cookie-b'
                [pscustomobject]@{ Token = 'synthetic-broker-token'; NotAfter = 3600 }
            }

            $result = Get-PurviewAccessToken -Resource 'https://example.test/'
            $result.AccessToken | Should -Be 'synthetic-broker-token'
            $script:purviewAccessTokenCache.Count | Should -Be 0
            $null = Get-PurviewAccessToken -Resource 'https://example.test/'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 2
        }
    }

    It 'does not refill the cache after a reconnect reuses the same session and cookie' {
        InModuleScope PurviewInternals {
            $session = $script:purviewPortalSession
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-cookie-a', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            $null = Connect-PurviewPortal -WebSession $session -SkipValidation

            Mock Get-PurviewJwtTokenDetail {
                $null = Connect-PurviewPortal -WebSession $script:purviewPortalSession -SkipValidation
                [pscustomobject]@{ ExpiresOnUtc = [datetime]::UtcNow.AddHours(1) }
            }

            { Get-PurviewAccessToken -Resource 'https://example.test/' } | Should -Throw '*active Purview portal connection changed*'
            [object]::ReferenceEquals($script:purviewPortalSession, $session) | Should -BeTrue
            $script:purviewAccessTokenCache.Count | Should -Be 0
        }
    }
}
