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

    It 'keeps token values out of default display and isolates both returned records from the cache' {
        InModuleScope PurviewInternals {
            $issued = Get-PurviewAccessToken -Resource 'https://example.test/'
            $display = $issued | Out-String
            $display | Should -Match 'ExpiresOnUtc'
            $display | Should -Not -Match 'synthetic-broker-token'
            $issued.AccessToken | Should -BeExactly 'synthetic-broker-token'
            $issued.AccessToken = 'first caller edit'

            $cached = Get-PurviewAccessToken -Resource 'https://example.test/'
            $cached.AccessToken | Should -BeExactly 'synthetic-broker-token'
            $cached.AccessToken = 'second caller edit'

            (Get-PurviewAccessToken -Resource 'https://example.test/').AccessToken |
                Should -BeExactly 'synthetic-broker-token'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 1
        }
    }

    It 'detaches nested metadata from both newly issued and cached records' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewJwtTokenDetail {
                [pscustomobject]@{
                    Audience = @('fixture-audience', [pscustomobject]@{ Marker = 'fixture-nested' })
                    Username = @('fixture-username')
                    ExpiresOnUtc = [datetime]::UtcNow.AddHours(1)
                }
            }

            $issued = Get-PurviewAccessToken -Resource 'https://example.test/'
            $issued.Audience[0] = 'edited first array'
            $issued.Audience[1].Marker = 'edited nested object'

            $cached = Get-PurviewAccessToken -Resource 'https://example.test/'
            $cached.Username[0] = 'edited second array'

            $next = Get-PurviewAccessToken -Resource 'https://example.test/'
            $next.Audience[0] | Should -BeExactly 'fixture-audience'
            $next.Audience[1].Marker | Should -BeExactly 'fixture-nested'
            $next.Username[0] | Should -BeExactly 'fixture-username'
            $next.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.AccessToken'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 1
        }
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

    It 'invalidates all resources after a fingerprint change observed <At>' -ForEach @(
        @{ At = 'before issuance' }
        @{ At = 'after successful issuance' }
        @{ At = 'after dispatch before token parsing restores the cookie' }
        @{ At = 'after failed issuance' }
        @{ At = 'when the cookie disappears' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ At = $At } {
            param($At)
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            $cookie = $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth']
            if ($At -eq 'before issuance') {
                $cookie.Value = 'fixture-cookie-b'
            }
            if ($At -eq 'when the cookie disappears') {
                $cookie.Expired = $true
            }

            Mock Invoke-PurviewPortalRequest {
                $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth'].Value = 'fixture-cookie-b'
                [pscustomobject]@{ Token = 'synthetic-broker-token'; NotAfter = 3600 }
            } -ParameterFilter { $Path -like '*%2Fsuccess' }
            Mock Invoke-PurviewPortalRequest {
                $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth'].Value = 'fixture-cookie-b'
                throw 'Synthetic broker failure.'
            } -ParameterFilter { $Path -like '*%2Ffailure' }

            switch ($At) {
                'after successful issuance' { $null = Get-PurviewAccessToken -Resource 'https://example.test/success' }
                'after dispatch before token parsing restores the cookie' {
                    Mock Get-PurviewJwtTokenDetail {
                        $script:purviewPortalSession.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth'].Value = 'fixture-cookie-a'
                        [pscustomobject]@{ ExpiresOnUtc = [datetime]::UtcNow.AddHours(1) }
                    }
                    $null = Get-PurviewAccessToken -Resource 'https://example.test/success'
                    $script:purviewAccessTokenCache.Count | Should -Be 0
                }
                'after failed issuance' {
                    { Get-PurviewAccessToken -Resource 'https://example.test/failure' } | Should -Throw '*Synthetic broker failure*'
                }
                default { $null = Get-PurviewAccessToken -Resource 'https://example.test/y' }
            }
            $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-cookie-a', '/api/Auth', 'purview.microsoft.com'))

            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 3
        }
    }

    It 'bypasses the cache for disagreeing broker cookies with <Comparison> values and resumes reuse when they agree' -ForEach @(
        @{ Comparison = 'linguistically different'; AlternateValue = 'fixture-cookie-b' }
        @{ Comparison = 'linguistically equal'; AlternateValue = 'fixture-cookie-a' + [char]0x00AD }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Comparison = $Comparison; AlternateValue = $AlternateValue } {
            param($Comparison, $AlternateValue)

            $session = $script:purviewPortalSession
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', $AlternateValue, '/', 'purview.microsoft.com'))
            $identityCookieValue = $session.Cookies.GetCookies($script:fixtureBrokerCookieUri)['sccauth'].Value
            if ($Comparison -eq 'linguistically equal') {
                $rootCookieValue = $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value
                ($identityCookieValue -ceq $rootCookieValue) | Should -BeTrue
                [string]::Equals($identityCookieValue, $rootCookieValue, [StringComparison]::Ordinal) | Should -BeFalse
                $identityCookieValue = $rootCookieValue
            }
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', $identityCookieValue, '/apiproxy', 'purview.microsoft.com'))
            Get-PurviewIdentityCookieFingerprint -WebSession $session | Should -Not -BeNullOrEmpty
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            $script:purviewAccessTokenCache.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 3

            $session.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value = 'fixture-cookie-a'
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            $null = Get-PurviewAccessToken -Resource 'https://example.test/x'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 4
        }
    }

    It 'preserves a replacement connection cache when the previous issuance fails' {
        InModuleScope PurviewInternals {
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $replacement.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-cookie-b', '/', 'purview.microsoft.com'))
            $replacement.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            $script:fixtureReplacementSession = $replacement
            Mock Invoke-PurviewPortalRequest {
                $null = Connect-PurviewPortal -WebSession $script:fixtureReplacementSession -SkipValidation
                $null = Get-PurviewAccessToken -Resource 'https://example.test/winner'
                throw 'Synthetic broker failure on the previous connection.'
            } -ParameterFilter { $Path -like '*%2Floser' }

            { Get-PurviewAccessToken -Resource 'https://example.test/loser' } | Should -Throw '*Synthetic broker failure on the previous connection*'
            [object]::ReferenceEquals($script:purviewPortalSession, $replacement) | Should -BeTrue
            $null = Get-PurviewAccessToken -Resource 'https://example.test/winner'
            $script:purviewAccessTokenCache.Count | Should -Be 1
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 2
        }
    }
}

Describe 'Get-PurviewAccessToken real JWT decoding' {
    BeforeEach { $null = Disconnect-PurviewPortal }
    AfterEach { $null = Disconnect-PurviewPortal }

    It 'copies a preferred username returned by the real JWT decoder' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-cookie', '/api/Auth', 'purview.microsoft.com'))
            Mock Invoke-WebRequest { throw 'Unexpected synthetic transport call.' }
            Mock Invoke-PurviewPortalRequest {
                $payload = @{
                    preferred_username = 'fixture-user@example.test'
                    aud = @('fixture-audience')
                    exp = [DateTimeOffset]::UtcNow.AddHours(1).ToUnixTimeSeconds()
                } | ConvertTo-Json -Compress
                $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
                [pscustomobject]@{ Token = "e30.$encoded."; NotAfter = 3600 }
            }

            $issued = Get-PurviewAccessToken -Resource 'https://example.test/'
            ($issued.Username -is [string]) | Should -BeTrue
            $issued.Username | Should -BeExactly 'fixture-user@example.test'
            $issued.Username = 'edited claim'
            $cached = Get-PurviewAccessToken -Resource 'https://example.test/'
            $cached.Username | Should -BeExactly 'fixture-user@example.test'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 1
        }
    }
}
