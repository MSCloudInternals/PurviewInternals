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

    It 'rejects <AliasMode> through <EntryPoint> with ErrorAction <Action> before mutating active state' -ForEach @(
        @{ AliasMode = 'the active session'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Stop' }
        @{ AliasMode = 'a shared cookie container'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore' }
        @{ AliasMode = 'a shared cookie container'; EntryPoint = 'Set-PurviewConnectionSettings'; Action = 'SilentlyContinue' }
        @{ AliasMode = 'a shared cookie container needing priming'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore'; SkipValidation = $true }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $setup = {
            param($Manifest, $AliasMode)
            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            $global:fixtureRequests = 0
            $global:activeSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $global:activeSession.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-active', '/', 'purview.microsoft.com'))
            $global:activeSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
            & $module {
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers)
                    $global:fixtureRequests++
                    $WebSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-rotation', '/', 'purview.microsoft.com'))
                    [pscustomobject]@{ StatusCode = 200 }
                }
                function script:Invoke-PurviewPortalRequest {
                    [CmdletBinding()]
                    param($Path, [switch]$RawResponse, [switch]$SkipConnectionRefresh)
                    $global:fixtureRequests++
                    throw 'Synthetic validation failure.'
                }
            }

            $global:activeConnection = Connect-PurviewPortal -WebSession $global:activeSession -UserAgent 'synthetic-active-agent' -SkipValidation -ErrorAction Stop
            $global:activeSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Expired = $true
            $global:candidate = $global:activeSession
            if ($AliasMode -like 'a shared cookie container*') {
                $global:candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $global:candidate.Cookies = $global:activeSession.Cookies
            }
            & $module {
                $script:purviewAccessTokenCache = @{ Marker = 'synthetic-cache' }
                $global:activeHeaders = $script:purviewPortalHeaders
                $global:activeCache = $script:purviewAccessTokenCache
                $global:activeRevision = $script:purviewConnectionRevision
            }
        }

        $runner = [powershell]::Create()
        try {
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).AddArgument($AliasMode).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $call = {
                param($EntryPoint, $Action, $SkipValidation)
                & $EntryPoint -WebSession $global:candidate -UserAgent 'synthetic-candidate-agent' -ErrorAction $Action -SkipValidation:$SkipValidation
            }
            $null = $runner.AddScript($call.ToString()).AddArgument($EntryPoint).AddArgument($Action).AddArgument([bool]$SkipValidation)
            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch { $failure = $_.Exception }

            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            while ($failure) {
                if ($failure -is [System.Management.Automation.RuntimeException]) {
                    $errorIds += $failure.ErrorRecord.FullyQualifiedErrorId
                }
                $failure = $failure.InnerException
            }

            $runner.Commands.Clear()
            $runner.Streams.Error.Clear()
            $inspection = {
                & (Get-Module PurviewInternals) {
                    [pscustomobject]@{
                        Requests = $global:fixtureRequests
                        CookieChanged = $null -ne $global:activeSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN']
                        UserAgentChanged = $global:activeSession.UserAgent -ne 'synthetic-active-agent'
                        SameState = [object]::ReferenceEquals($script:purviewPortalSession, $global:activeSession) -and
                            [object]::ReferenceEquals($script:purviewPortalConnection, $global:activeConnection) -and
                            [object]::ReferenceEquals($script:purviewPortalHeaders, $global:activeHeaders) -and
                            [object]::ReferenceEquals($script:purviewAccessTokenCache, $global:activeCache) -and
                            [object]::ReferenceEquals($script:purviewConnectionRevision, $global:activeRevision)
                    }
                }
            }
            $state = $runner.AddScript($inspection.ToString()).Invoke()[0]
            $state.CookieChanged | Should -BeFalse -Because 'the candidate must not prime the active cookie container'
            $state.UserAgentChanged | Should -BeFalse
            $state.Requests | Should -Be 0
            $state.SameState | Should -BeTrue
            $output | Should -BeNullOrEmpty
            ($errorIds -join ',') | Should -Match 'PurviewReconnectSessionAliased'
        }
        finally { $runner.Dispose() }
    }

    It 'preserves independent sessions, prepared local reconnect, and reuse after disconnect' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw 'Unexpected network request.' }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($candidate in @($session, $replacement)) {
                $candidate.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-cookie', '/', 'purview.microsoft.com'))
                $candidate.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
            }

            $connection = Connect-PurviewPortal -WebSession $session -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $session) | Should -BeTrue

            $connection = Connect-PurviewPortal -WebSession $replacement -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $replacement) | Should -BeTrue

            $localCandidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $localCandidate.Cookies = $replacement.Cookies
            $oldRevision = $script:purviewConnectionRevision
            $null = Connect-PurviewPortal -WebSession $localCandidate -SkipValidation -ErrorAction Stop
            [object]::ReferenceEquals($script:purviewPortalSession, $localCandidate) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewConnectionRevision, $oldRevision) | Should -BeFalse

            $null = Disconnect-PurviewPortal
            $connection = Connect-PurviewPortal -WebSession $localCandidate -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $localCandidate) | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }
}
