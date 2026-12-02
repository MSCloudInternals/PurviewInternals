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
            $script:purviewAccessTokenCache['https://example.test/|'] = @{
                CookieFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $script:purviewPortalSession -BrokerOnly
                TokenRecord = [pscustomobject]@{
                    AccessToken = 'old token fixture'
                    ExpiresOnUtc = [datetime]::UtcNow.AddHours(1)
                }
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
            Mock Set-PurviewConnectionSettingsCore { throw 'Unexpected synthetic connection adoption.' }

            { Connect-PurviewPortal -SkipValidation } | Should -Throw '*disconnected during the operation*'
            Get-PurviewConnection | Should -BeNullOrEmpty
            Should -Invoke Set-PurviewConnectionSettingsCore -Times 0 -Exactly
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

Describe 'Purview disconnect during request dispatch' {
    It 'does not dispatch a prepared <Route> request after serialization disconnects' -ForEach @(
        @{ Route = 'Service' }
        @{ Route = 'Portal' }
        @{ Route = 'Proxy' }
        @{ Route = 'Page' }
        @{ Route = 'AdminRead' }
        @{ Route = 'AdminWrite' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Route = $Route } {
            param($Route)
            $null = Disconnect-PurviewPortal
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'old synthetic session', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'old synthetic xsrf', '/', 'purview.microsoft.com'))
            $null = Connect-PurviewPortal -WebSession $session -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation
            $script:purviewAccessTokenCache['https://api.purview-service.microsoft.com/|73c2949e-da2d-457a-9607-fcc665198967'] = @{
                CookieFingerprint = Get-PurviewIdentityCookieFingerprint -WebSession $session -BrokerOnly
                TokenRecord = [pscustomobject]@{
                    AccessToken = 'old synthetic authorization'
                    ExpiresOnUtc = [datetime]::UtcNow.AddHours(1)
                }
            }
            $script:serializedDisconnectFixture = $false
            $body = [pscustomobject]@{}
            $body | Add-Member -MemberType ScriptProperty -Name Status -Value {
                $script:serializedDisconnectFixture = $true
                $null = Disconnect-PurviewPortal
                'synthetic'
            }

            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
            }

            $errorRecord = try {
                switch ($Route) {
                    'Service' { Invoke-PurviewServiceRequest -Path '/fixture' -Method Post -Body $body }
                    'Portal' { Invoke-PurviewPortalRequest -Path '/api/fixture' -Method Post -Body $body }
                    'Proxy' { Invoke-PurviewProxyRequest -Path '/fixture' -Method Post -Body $body }
                    'Page' { Invoke-PurviewPageRequest -Path '/fixture' -Method Post -Body $body }
                    'AdminRead' {
                        Invoke-PurviewAdminApiCommand -CmdletName 'Get-Fixture' -RefererPath '/' -ClientPage '/' -Parameters @{ Payload = $body }
                    }
                    'AdminWrite' {
                        Invoke-PurviewAdminApiCommand -CmdletName 'Set-Fixture' -RefererPath '/' -ClientPage '/' -Parameters @{ Payload = $body }
                    }
                }
            }
            catch { $_ }

            $script:serializedDisconnectFixture | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
            $errorRecord.FullyQualifiedErrorId | Should -Match 'PurviewPortalDisconnected'
            Get-PurviewConnection | Should -BeNullOrEmpty
        }
    }

    It 'does not evaluate a browser-routed request after header serialization disconnects' {
        InModuleScope PurviewInternals {
            $script:serializedBrowserHeader = $false
            $header = [pscustomobject]@{}
            $header | Add-Member -MemberType ScriptProperty -Name Value -Value {
                $script:serializedBrowserHeader = $true
                $null = Disconnect-PurviewPortal
                'synthetic'
            }

            Mock Resolve-PurviewBrowserPath { 'synthetic-browser' }
            Mock Test-Path { $true }
            Mock Get-PurviewUnusedTcpPort { 12345 }
            Mock Start-PurviewBrowserProcess { [pscustomobject]@{ Id = 12345 } }
            Mock Stop-PurviewBrowserProcess {}
            Mock Get-PurviewBrowserCdpVersion { @{ webSocketDebuggerUrl = 'ws://synthetic-browser' } }
            Mock Get-PurviewBrowserPreferredTargetContext {
                [pscustomobject]@{ Type = 'page'; Url = 'https://purview.microsoft.com/'; WebSocketUrl = 'ws://synthetic-page' }
            }
            Mock Start-Sleep {}
            Mock Invoke-PurviewBrowserDevToolsCommand {}

            $errorRecord = try {
                Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ProfilePath 'synthetic-profile' -Headers @{ Synthetic = $header }
            }
            catch { $_ }

            $script:serializedBrowserHeader | Should -BeTrue
            $errorRecord.FullyQualifiedErrorId | Should -Match 'PurviewPortalDisconnected'
            Should -Invoke Invoke-PurviewBrowserDevToolsCommand -Times 0 -Exactly
            Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
        }
    }

    It 'reports an already attempted admin write and never resends it after disconnect' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic session', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic xsrf', '/', 'purview.microsoft.com'))
            $null = Connect-PurviewPortal -WebSession $session -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation
            Mock Invoke-WebRequest {
                $null = Disconnect-PurviewPortal
                [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
            }

            $errorRecord = try {
                Invoke-PurviewAdminApiCommand -CmdletName 'Set-Fixture' -RefererPath '/' -ClientPage '/'
            }
            catch { $_ }

            $errorRecord.FullyQualifiedErrorId | Should -Match 'PurviewPortalDisconnected'
            $errorRecord.Exception.Message | Should -Match 'request was already attempted'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            Get-PurviewConnection | Should -BeNullOrEmpty
        }
    }

    It 'stops an actual quarantine setter after its read completes on the old connection under <Mode>' -ForEach @(
        @{ Mode = 'Default'; Action = $null }
        @{ Mode = 'Ignore'; Action = 'Ignore' }
    ) {
        $exercise = {
            param($Manifest, $Action)
            $global:purviewFixtureReads = 0
            $global:purviewFixtureWrites = 0
            $global:purviewFixtureReadUsedA = $false
            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            & $module {
                $script:syntheticSessionA = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $script:syntheticSessionB = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                foreach ($session in @($script:syntheticSessionA, $script:syntheticSessionB)) {
                    $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic session', '/', 'purview.microsoft.com'))
                    $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic xsrf', '/', 'purview.microsoft.com'))
                }
                $null = Connect-PurviewPortal -WebSession $script:syntheticSessionA -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRetryCount, $MaximumRedirection, $SkipHttpErrorCheck)
                    if ($Uri -like '*/InvokeCommand') {
                        $global:purviewFixtureWrites++
                        return [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
                    }
                    $global:purviewFixtureReads++
                    if ($global:purviewFixtureReads -eq 1) {
                        $global:purviewFixtureReadUsedA = [object]::ReferenceEquals($WebSession, $script:syntheticSessionA)
                        $null = Disconnect-PurviewPortal
                        $null = Connect-PurviewPortal -WebSession $script:syntheticSessionB -TenantId '22222222-2222-2222-2222-222222222222' -SkipValidation
                    }
                    [pscustomobject]@{
                        StatusCode = 200
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"ResultData":[{"SpoQuarantineFileSettings":{"SpoQuarantineLocation":"https://example.test/old","SpoQuarantineText":"old synthetic message"}}]}'
                    }
                }
            }
            $parameters = @{ Location = 'https://example.test/new'; PassThru = $true; Confirm = $false }
            if ($Action) { $parameters.ErrorAction = $Action }
            Set-PurviewDlpFileQuarantineSetting @parameters
        }

        $runner = [powershell]::Create()
        try {
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($exercise.ToString()).AddArgument($manifest).AddArgument($Action)
            $output = @()
            $invocationFailure = $null
            try { $output = @($runner.Invoke()) }
            catch { $invocationFailure = $_.Exception }
            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('purviewFixtureReadUsedA') | Should -BeTrue
            $state.GetVariable('purviewFixtureWrites') | Should -Be 0
            $state.GetVariable('purviewFixtureReads') | Should -Be 1
            $output | Should -BeNullOrEmpty
            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            while ($invocationFailure) {
                if ($invocationFailure -is [System.Management.Automation.IContainsErrorRecord]) {
                    $errorIds += $invocationFailure.ErrorRecord.FullyQualifiedErrorId
                }
                $invocationFailure = $invocationFailure.InnerException
            }
            ($errorIds -join ' ') | Should -Match 'PurviewPortalDisconnected'
            $runner.Commands.Clear()
            $null = $runner.AddScript('(Get-PurviewConnection).TenantId')
            @($runner.Invoke())[0] | Should -Be '22222222-2222-2222-2222-222222222222'
        }
        finally { $runner.Dispose() }
    }
}
