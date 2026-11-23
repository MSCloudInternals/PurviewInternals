Describe 'Disconnect-PurviewPortal' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $null = Disconnect-PurviewPortal
            Mock Invoke-WebRequest { throw 'Unexpected synthetic transport call.' }
        }
    }

    It 'clears a <Mode> connection and preserves caller-owned state' -ForEach @(
        @{ Mode = 'Browser' }
        @{ Mode = 'Manual' }
        @{ Mode = 'WebSession' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Mode = $Mode } {
            param($Mode)
            Mock Invoke-PurviewBrowserAuthentication {
                [pscustomobject]@{
                    SccAuthCookieValue = 'fixture-scc'
                    Cookies = @(
                        [pscustomobject]@{ name = 'sccauth'; value = 'fixture-scc'; domain = '.purview.microsoft.com'; path = '/' }
                        [pscustomobject]@{ name = 'XSRF-TOKEN'; value = 'fixture-xsrf'; domain = '.purview.microsoft.com'; path = '/' }
                    )
                    BrowserPath = 'synthetic browser executable'
                    ProfilePath = 'synthetic profile metadata'
                }
            }
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
                [pscustomobject]@{ StatusCode = 200 }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
            Mock Remove-Item {}
            Mock Stop-PurviewBrowserProcess {}
            $candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $candidate.Cookies.Add([System.Net.Cookie]::new('sccauth', 'owner-cookie', '/', 'purview.microsoft.com'))
            $candidate.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'owner-xsrf', '/', 'purview.microsoft.com'))
            $candidate.Headers['X-Owner-Fixture'] = 'owner-header'
            $cookieContainer = $candidate.Cookies

            $connected = switch ($Mode) {
                'Browser' { Connect-PurviewPortal -SkipValidation }
                'Manual' { Connect-PurviewPortal -SccAuth 'fixture-scc' -SkipValidation }
                'WebSession' { Connect-PurviewPortal -WebSession $candidate -SkipValidation }
            }
            $connected | Should -Not -BeNullOrEmpty
            $expectedSource = @{ Browser = 'BrowserCookies'; Manual = 'PortalCookies'; WebSession = 'WebSession' }[$Mode]
            $connected.Source | Should -Be $expectedSource
            $script:purviewPortalHeaders['X-Old-Fixture'] = 'old header'
            $script:purviewAccessTokenCache['https://example.test/|'] = [pscustomobject]@{
                AccessToken = 'old token fixture'
                ExpiresOnUtc = [datetime]::UtcNow.AddHours(1)
            }
            (Get-PurviewAccessToken -Resource 'https://example.test/').AccessToken | Should -Be 'old token fixture'

            $status = Disconnect-PurviewPortal

            $status.PSObject.TypeNames[0] | Should -Be 'PurviewPortal.DisconnectResult'
            $status.WasConnected | Should -BeTrue
            @($status.PSObject.Properties.Name) -join ',' | Should -Be 'WasConnected'
            Get-PurviewConnection | Should -BeNullOrEmpty
            $script:purviewPortalSession | Should -BeNullOrEmpty
            $script:purviewPortalHeaders.Count | Should -Be 0
            $script:purviewAccessTokenCache.Count | Should -Be 0
            { Get-PurviewAccessToken -Resource 'https://example.test/' } | Should -Throw '*No Purview portal session*'
            { Get-PurviewCachedRole } | Should -Throw '*No Purview portal session*'

            [object]::ReferenceEquals($candidate.Cookies, $cookieContainer) | Should -BeTrue
            $candidate.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'owner-cookie'
            $candidate.Headers['X-Owner-Fixture'] | Should -Be 'owner-header'
            Should -Invoke Invoke-WebRequest -Times ([int]($Mode -eq 'Manual')) -Exactly
            Should -Invoke Remove-Item -Times 0 -Exactly
            Should -Invoke Stop-PurviewBrowserProcess -Times 0 -Exactly

            if ($Mode -eq 'WebSession') {
                (Connect-PurviewPortal -WebSession $candidate -SkipValidation).Source | Should -Be 'WebSession'
                [object]::ReferenceEquals($script:purviewPortalSession, $candidate) | Should -BeTrue
            }
        }
    }

    It 'reports an already disconnected session while clearing orphaned state' {
        InModuleScope PurviewInternals {
            $script:purviewPortalConnection = [pscustomobject]@{ Source = 'old metadata fixture' }
            $script:purviewPortalHeaders = @{ 'X-Old-Fixture' = 'old header' }
            $script:purviewAccessTokenCache = @{ OldEntry = 'old cache fixture' }

            (Disconnect-PurviewPortal).WasConnected | Should -BeFalse
            (Disconnect-PurviewPortal).WasConnected | Should -BeFalse
            Get-PurviewConnection | Should -BeNullOrEmpty
            $script:purviewPortalHeaders.Count | Should -Be 0
            $script:purviewAccessTokenCache.Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'rejects a browser result after a disconnect before artifacts are adopted' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewBrowserAuthentication {
                $null = Disconnect-PurviewPortal
                [pscustomobject]@{ SccAuthCookieValue = 'late fixture' }
            }
            Mock Connect-PurviewAuthArtifactSet { throw 'Unexpected synthetic artifact handoff.' }

            { Connect-PurviewPortalByBrowser -SkipValidation } | Should -Throw '*disconnected during the operation*'
            Get-PurviewConnection | Should -BeNullOrEmpty
            Should -Invoke Connect-PurviewAuthArtifactSet -Times 0 -Exactly
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'rejects a browser bootstrap result after a disconnect before setting a connection' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewBrowserAuthentication { [pscustomobject]@{ EstsAuthCookieValue = 'fixture' } }
            Mock Invoke-WebRequest {
                $null = Disconnect-PurviewPortal
                $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'late fixture', '/', 'purview.microsoft.com'))
                [pscustomobject]@{ StatusCode = 200 }
            }
            Mock Set-PurviewConnectionSettings { throw 'Unexpected synthetic connection adoption.' }

            { Connect-PurviewPortal -SkipValidation } | Should -Throw '*disconnected during the operation*'
            Get-PurviewConnection | Should -BeNullOrEmpty
            Should -Invoke Set-PurviewConnectionSettings -Times 0 -Exactly
        }
    }

    It 'neither publishes nor restores state after disconnect during <Outcome> validation' -ForEach @(
        @{ Outcome = 'successful'; Fail = $false }
        @{ Outcome = 'failed'; Fail = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Fail = $Fail } {
            param($Fail)
            $script:fixtureValidationFails = $Fail
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{ Source = 'previous connection fixture' }
            $script:purviewPortalHeaders = @{ 'X-Old-Fixture' = 'old header' }
            $script:purviewAccessTokenCache = @{ OldEntry = 'old cache fixture' }
            Mock Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'fixture' } }
            Mock Invoke-PurviewPortalRequest {
                $null = Disconnect-PurviewPortal
                if ($script:fixtureValidationFails) { throw 'Synthetic validation failure.' }
                [pscustomobject]@{ StatusCode = 200 }
            }

            { Connect-PurviewPortal -SccAuth 'new fixture' } | Should -Throw '*disconnected during the operation*'
            Get-PurviewConnection | Should -BeNullOrEmpty
            $script:purviewPortalSession | Should -BeNullOrEmpty
            $script:purviewPortalHeaders.Count | Should -Be 0
            $script:purviewAccessTokenCache.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPortalRequest -Times 1 -Exactly
        }
    }

    It 'preserves a new connection when validation from before a disconnect later fails' {
        InModuleScope PurviewInternals {
            Mock Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'fixture' } }
            Mock Invoke-PurviewPortalRequest {
                $null = Disconnect-PurviewPortal
                $null = Connect-PurviewPortal -SccAuth 'after-disconnect fixture' -ClientVersion '2.0.0' -SkipValidation
                throw 'Synthetic older validation failure.'
            }

            { Connect-PurviewPortal -SccAuth 'before-disconnect fixture' -ClientVersion '1.0.0' } |
                Should -Throw '*disconnected during the operation*'
            (Get-PurviewConnection).ClientVersion | Should -Be '2.0.0'
            $script:purviewPortalHeaders['client-version'] | Should -Be '2.0.0'
            $script:purviewAccessTokenCache.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPortalRequest -Times 1 -Exactly
        }
    }

    It 'rejects a refresh result after a disconnect before publishing headers' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{ Source = 'previous connection fixture' }
            Mock Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'fixture' } }
            Mock Invoke-WebRequest {
                $null = Disconnect-PurviewPortal
                [pscustomobject]@{ Content = '<html></html>' }
            }
            Mock Invoke-PurviewPortalRequest { throw 'Unexpected synthetic metadata request.' }

            { Update-PurviewConnectionSettings } | Should -Throw '*disconnected during the operation*'
            Get-PurviewConnection | Should -BeNullOrEmpty
            $script:purviewPortalHeaders.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPortalRequest -Times 0 -Exactly
        }
    }

    It 'does not refill the cache with a token response after a disconnect' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Invoke-PurviewPortalRequest {
                $null = Disconnect-PurviewPortal
                [pscustomobject]@{ Token = 'late fixture' }
            }
            Mock Get-PurviewJwtTokenDetail { throw 'Unexpected synthetic token parsing.' }

            { Get-PurviewAccessToken -Resource 'https://example.test/' } | Should -Throw '*disconnected during the operation*'
            $script:purviewAccessTokenCache.Count | Should -Be 0
            Should -Invoke Get-PurviewJwtTokenDetail -Times 0 -Exactly
        }
    }
}
