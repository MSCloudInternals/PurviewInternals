Describe 'Invoke-PurviewBrowserAuthentication helpers' {
    It 'quotes browser arguments that contain spaces' {
        InModuleScope PurviewInternals {
            $result = Format-PurviewBrowserProcessArgumentList -Arguments @(
                '--user-data-dir=C:\Temp\Purview Browser Profile'
                '--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
                'https://purview.microsoft.com/start here'
            )

            $result | Should -Contain '--user-data-dir="C:\Temp\Purview Browser Profile"'
            $result | Should -Contain '--user-agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64)"'
            $result | Should -Contain '"https://purview.microsoft.com/start here"'
        }
    }

    It 'retries with a temporary private profile and preserves the explicit profile when TEMP is unset' {
        $configuredProfile = Join-Path $TestDrive 'configured profile'
        $null = New-Item -ItemType Directory -Path $configuredProfile
        $marker = Join-Path $configuredProfile 'marker'
        Set-Content -LiteralPath $marker -Value 'persistent fixture'

        InModuleScope PurviewInternals -Parameters @{ ConfiguredProfile = $configuredProfile; Marker = $marker } {
            param($ConfiguredProfile, $Marker)
            $script:launchArgumentSets = @()
            $script:nextProcessId = 100

            Mock Resolve-PurviewBrowserPath { 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
            Mock Start-Sleep { }
            Mock Stop-PurviewBrowserProcess { }

            $script:portIndex = 0
            Mock Get-PurviewUnusedTcpPort {
                $script:portIndex++
                if ($script:portIndex -eq 1) {
                    return 9222
                }

                return 9223
            }

            Mock Start-PurviewBrowserProcess {
                $script:launchArgumentSets += ,@($ArgumentList)
                if ($script:launchArgumentSets.Count -eq 2 -and ($IsLinux -or $IsMacOS) -and
                    [IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                    $profileArgument = $ArgumentList | Where-Object { $_ -like '--user-data-dir=*' }
                    $recoveryProfile = $profileArgument.Substring('--user-data-dir='.Length)
                    [int][IO.File]::GetUnixFileMode($recoveryProfile) | Should -Be 448 # Unix mode 0700
                }

                $process = [pscustomobject]@{
                    Id       = $script:nextProcessId
                    HasExited = $false
                }

                $script:nextProcessId++
                $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
                $null = $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {
                    param($TimeoutMilliseconds)
                    $this.HasExited = $true
                    return $true
                } -PassThru

                return $process
            }

            Mock Get-PurviewBrowserCdpVersion {
                param($Port, $TimeoutSeconds)

                if ($Port -eq 9222) {
                    throw "Timed out waiting for the browser DevTools endpoint on port $Port."
                }

                return [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }

            Mock Get-PurviewBrowserPreferredTargetContext {
                [pscustomobject]@{
                    Url          = 'https://purview.microsoft.com/'
                    Title        = 'Microsoft Purview'
                    Type         = 'page'
                    WebSocketUrl = 'ws://purview-browser'
                }
            }

            Mock Get-PurviewBrowserCookieJar {
                @(
                    [pscustomobject]@{
                        name   = 'sccauth'
                        value  = 'scc-cookie'
                        domain = '.purview.microsoft.com'
                    }
                )
            }

            $savedTemp = $env:TEMP
            try {
                $env:TEMP = $null
                $result = Invoke-PurviewBrowserAuthentication -ProfilePath $ConfiguredProfile -TimeoutSeconds 30
            }
            finally {
                $env:TEMP = $savedTemp
            }

            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
            $result.Cookies.Count | Should -Be 1
            $result.Cookies[0].name | Should -Be 'sccauth'
            $script:launchArgumentSets.Count | Should -Be 2
            $script:launchArgumentSets[0] | Should -Contain "--user-data-dir=$ConfiguredProfile"
            $script:launchArgumentSets[0] | Should -Not -Contain '--inprivate'
            $script:launchArgumentSets[1] | Should -Contain '--inprivate'
            $script:launchArgumentSets[1] | Should -Contain "--user-data-dir=$($result.ProfilePath)"
            Split-Path -Leaf $result.ProfilePath | Should -Match '^PurviewInternals-Browser-Retry-.+'
            Test-Path -LiteralPath $result.ProfilePath | Should -BeFalse
            Get-Content -LiteralPath $Marker | Should -Be 'persistent fixture'
            Should -Invoke Stop-PurviewBrowserProcess -Times 2 -Exactly
        }
    }

    It 'uses the Unix TMPDIR and cleans up a private profile on <Outcome>' -Skip:(-not ($IsLinux -or $IsMacOS)) -ForEach @(
        @{ Outcome = 'success'; Fail = $false }
        @{ Outcome = 'failure'; Fail = $true }
    ) {
        $tempRoot = Join-Path $TestDrive "temporary root for private profile $Outcome"
        $null = New-Item -ItemType Directory -Path $tempRoot
        $savedTemp = $env:TEMP
        $savedTmpDir = $env:TMPDIR

        try {
            $env:TEMP = $null
            $env:TMPDIR = $tempRoot
            InModuleScope PurviewInternals -Parameters @{ TempRoot = $tempRoot; Fail = $Fail } {
                param($TempRoot, $Fail)
                $script:launchedPrivateProfile = $null
                $script:privateProfileExistedAtLaunch = $false
                $script:privateProfileMode = $null

                Mock Resolve-PurviewBrowserPath { 'fake browser executable' }
                Mock Get-PurviewUnusedTcpPort { 9222 }
                Mock Start-Sleep { }
                Mock Stop-PurviewBrowserProcess { }
                Mock Start-PurviewBrowserProcess {
                    $ArgumentList | Should -Contain '--inprivate'
                    $profileArgument = $ArgumentList | Where-Object { $_ -like '--user-data-dir=*' }
                    $script:launchedPrivateProfile = $profileArgument.Substring('--user-data-dir='.Length)
                    $script:privateProfileExistedAtLaunch = Test-Path -LiteralPath $script:launchedPrivateProfile -PathType Container
                    if ([IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                        $script:privateProfileMode = [IO.File]::GetUnixFileMode($script:launchedPrivateProfile)
                    }
                    [pscustomobject]@{ Id = 100; HasExited = $false }
                }
                Mock Get-PurviewBrowserCdpVersion {
                    [pscustomobject]@{ webSocketDebuggerUrl = 'ws://purview-browser' }
                }
                Mock Get-PurviewBrowserPreferredTargetContext {
                    [pscustomobject]@{ WebSocketUrl = 'ws://purview-browser' }
                }
                Mock Get-PurviewBrowserCookieJar {
                    [pscustomobject]@{ name = 'sccauth'; value = 'scc-cookie'; domain = '.purview.microsoft.com' }
                }

                if ($Fail) {
                    Mock Get-PurviewBrowserCdpVersion { throw 'Synthetic DevTools startup failure.' }
                    { Invoke-PurviewBrowserAuthentication -PrivateSession -TimeoutSeconds 30 } |
                        Should -Throw '*failed at BrowserStartup*'
                }
                else {
                    $result = Invoke-PurviewBrowserAuthentication -PrivateSession -TimeoutSeconds 30
                    $result.SccAuthCookieValue | Should -Be 'scc-cookie'
                    $result.ProfilePath | Should -Be $script:launchedPrivateProfile
                }

                $script:privateProfileExistedAtLaunch | Should -BeTrue
                (Split-Path -Parent $script:launchedPrivateProfile) | Should -Be $TempRoot
                (Split-Path -Leaf $script:launchedPrivateProfile) | Should -Match '^PurviewInternals-Browser-.+'
                if ([IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                    [int]$script:privateProfileMode | Should -Be 448
                }
                Test-Path -LiteralPath $script:launchedPrivateProfile | Should -BeFalse
                Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
            }
        }
        finally {
            $env:TMPDIR = $savedTmpDir
            $env:TEMP = $savedTemp
        }
    }

    It 'keeps polling after an empty first poll when the starter exits and DevTools stays reachable' {
        InModuleScope PurviewInternals {
            Mock Resolve-PurviewBrowserPath { 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
            Mock Get-PurviewBrowserDefaultProfilePath { 'C:\PurviewBrowserProfile' }
            Mock Test-Path { $false }
            Mock New-Item { }
            Mock Remove-Item { }
            Mock Start-Sleep { }
            Mock Stop-PurviewBrowserProcess { }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-PurviewBrowserProcess {
                $process = [pscustomobject]@{
                    Id        = 100
                    HasExited = $true
                }

                $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
                return $process
            }
            Mock Get-PurviewBrowserCdpVersion {
                [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }
            Mock Get-PurviewBrowserTargetList {
                [pscustomobject]@{
                    url          = 'https://purview.microsoft.com/'
                    title        = 'Microsoft Purview'
                    type         = 'page'
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }
            $script:pollCount = 0
            Mock Get-PurviewBrowserCookieJar {
                $script:pollCount++
                if ($script:pollCount -eq 1) {
                    return @()
                }
                @(
                    [pscustomobject]@{
                        name   = 'sccauth'
                        value  = 'scc-cookie'
                        domain = '.purview.microsoft.com'
                    }
                )
            }

            $result = Invoke-PurviewBrowserAuthentication -TimeoutSeconds 30
            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
            Should -Invoke Get-PurviewBrowserTargetList -Times 2 -Exactly
            Should -Invoke Get-PurviewBrowserCookieJar -Times 2 -Exactly
            Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Remove-Item -Times 0 -Exactly
        }
    }

    It 'reports <Status> with fixed diagnostics and no second launch' -ForEach @(
        @{ Status = 'timeout'; Cancelled = $false; ErrorId = 'PurviewBrowserSignInTimedOut' }
        @{ Status = 'cancellation'; Cancelled = $true; ErrorId = 'PurviewBrowserSignInCancelled' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Profile = $TestDrive; Cancelled = $Cancelled; ExpectedError = $ErrorId } {
            param($Profile, $Cancelled, $ExpectedError)
            $script:refuseTargetConnection = $Cancelled
            $script:clockReads = 0
            Mock Resolve-PurviewBrowserPath { 'fake browser executable' }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-Sleep {}
            Mock Stop-PurviewBrowserProcess {}
            Mock Start-PurviewBrowserProcess { [pscustomobject]@{ HasExited = $true } }
            Mock Get-Date {
                $script:clockReads++
                $now = [datetime]::new(2026, 1, 1)
                if ($script:clockReads -gt 2) { return $now.AddMinutes(1) }
                return $now
            }
            Mock Get-PurviewBrowserCdpVersion { [pscustomobject]@{ webSocketDebuggerUrl = 'ws://purview-browser' } }
            Mock Get-PurviewBrowserTargetList {
                if ($script:refuseTargetConnection) {
                    throw [System.Net.Sockets.SocketException]::new([int][System.Net.Sockets.SocketError]::ConnectionRefused)
                }

                [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                    url = 'https://example.test/callback?test=private-url-marker'
                    title = 'private-title-marker'
                    type = 'page'
                }
            }
            Mock Get-PurviewBrowserCookieJar { throw 'private-exception-marker' }

            $browserParameters = if ($Cancelled) { @{ ProfilePath = $Profile } } else { @{ PrivateSession = $true } }
            $emitted = [System.Collections.Generic.List[object]]::new()
            try {
                Invoke-PurviewBrowserAuthentication @browserParameters -TimeoutSeconds 30 -Verbose 4>&1 |
                    ForEach-Object { $emitted.Add($_) }
            }
            catch {
                $emitted.Add($_)
            }

            @($emitted | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 1
            $emitted[$emitted.Count - 1].FullyQualifiedErrorId.Split(',')[0] | Should -Be $ExpectedError
            ($emitted -join ' ') | Should -Not -Match 'private-(url|title|exception)-marker'
            Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
        }
    }

    It 'prefers Purview pages when selecting a DevTools target' {
        InModuleScope PurviewInternals {
            Mock Invoke-RestMethod {
                @(
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://example.com/'
                        title = 'Example'
                        webSocketDebuggerUrl = 'ws://example'
                    }
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://purview.microsoft.com/settings/application-settings/cc'
                        title = 'Purview'
                        webSocketDebuggerUrl = 'ws://purview'
                    }
                )
            }

            $result = Get-PurviewBrowserPreferredTargetContext -Port 9222 -FallbackWebSocketUrl 'ws://fallback'
            $result.WebSocketUrl | Should -Be 'ws://purview'
            $result.Url | Should -Be 'https://purview.microsoft.com/settings/application-settings/cc'
        }
    }

    It 'prefers web pages over extension targets when no Purview page is available yet' {
        InModuleScope PurviewInternals {
            Mock Invoke-RestMethod {
                @(
                    [pscustomobject]@{
                        type = 'page'
                        url = 'chrome-extension://abc123/background.html'
                        title = 'Extension'
                        webSocketDebuggerUrl = 'ws://extension'
                    }
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://login.microsoftonline.com/common/oauth2/authorize'
                        title = 'Sign in'
                        webSocketDebuggerUrl = 'ws://login'
                    }
                )
            }

            $result = Get-PurviewBrowserPreferredTargetContext -Port 9222 -FallbackWebSocketUrl 'ws://fallback'
            $result.WebSocketUrl | Should -Be 'ws://login'
            $result.Url | Should -Be 'https://login.microsoftonline.com/common/oauth2/authorize'
        }
    }

    It 'prefers ESTSAUTHPERSISTENT over other ESTS cookies' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewBestBrowserEstsCookie -Cookies @(
                [pscustomobject]@{
                    name = 'ESTSAUTH'
                    value = 'short-cookie'
                }
                [pscustomobject]@{
                    name = 'ESTSAUTHPERSISTENT'
                    value = 'preferred-cookie'
                }
            )

            $result.value | Should -Be 'preferred-cookie'
        }
    }

    It 'waits for the grace period before completing on ESTS cookies alone' {
        InModuleScope PurviewInternals {
            Mock Get-Date { [datetime]'2026-05-30T00:00:30Z' }

            $result = Test-PurviewBrowserAuthenticationCompletion -EstsCookie ([pscustomobject]@{ name = 'ESTSAUTHPERSISTENT'; value = 'cookie-value' }) -FirstEstsCookieObservedAt ([datetime]'2026-05-30T00:00:00Z') -Deadline ([datetime]'2026-05-30T00:10:00Z')
            $result | Should -BeFalse
        }
    }

    It 'completes after the grace period when only ESTS cookies are available' {
        InModuleScope PurviewInternals {
            Mock Get-Date { [datetime]'2026-05-30T00:00:50Z' }

            $result = Test-PurviewBrowserAuthenticationCompletion -EstsCookie ([pscustomobject]@{ name = 'ESTSAUTHPERSISTENT'; value = 'cookie-value' }) -FirstEstsCookieObservedAt ([datetime]'2026-05-30T00:00:00Z') -Deadline ([datetime]'2026-05-30T00:10:00Z')
            $result | Should -BeTrue
        }
    }

    It 'bounds a stalled DevTools close command on a local synthetic endpoint' {
        InModuleScope PurviewInternals {
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
            $listener.Start()
            try {
                # The listener accepts a TCP handshake through its backlog and deliberately sends no response.
                $timer = [System.Diagnostics.Stopwatch]::StartNew()
                $failure = try {
                    Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl "ws://127.0.0.1:$($listener.LocalEndpoint.Port)" -Method 'Browser.close' -TimeoutMilliseconds 200
                }
                catch {
                    $_
                }
                $timer.Stop()
                $failure.Exception | Should -BeOfType ([TimeoutException])
                $failure.Exception.Message | Should -Be 'The browser DevTools command timed out.'
                $timer.ElapsedMilliseconds | Should -BeLessThan 5000
            }
            finally {
                $listener.Stop()
            }
        }
    }

    It 'forces the launched process to stop when graceful shutdown fails' {
        InModuleScope PurviewInternals {
            $process = [pscustomobject]@{ Id = 100; HasExited = $false }
            Mock Invoke-PurviewBrowserDevToolsCommand { throw 'synthetic-close-failure' }
            Mock Wait-PurviewBrowserProcessExit { $false }
            Mock Stop-Process {}

            $messages = Stop-PurviewBrowserProcess -Process $process -BrowserWebSocketUrl 'ws://purview-browser' -CloseTimeoutMilliseconds 750 -Verbose 4>&1

            ($messages -join ' ') | Should -Match 'Graceful browser shutdown did not complete'
            ($messages -join ' ') | Should -Not -Match 'synthetic-close-failure'
            Should -Invoke Invoke-PurviewBrowserDevToolsCommand -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Browser.close' -and $TimeoutMilliseconds -eq 750
            }
            Should -Invoke Stop-Process -Times 1 -Exactly -ParameterFilter { $Id -eq 100 -and $Force }
            Should -Invoke Wait-PurviewBrowserProcessExit -Times 1 -Exactly -ParameterFilter { $TimeoutMilliseconds -eq 1000 }
        }
    }

    It 'closes the browser through DevTools even when the starter process already exited' {
        InModuleScope PurviewInternals {
            $process = [pscustomobject]@{
                Id        = 100
                HasExited = $true
            }

            $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
            Mock Invoke-PurviewBrowserDevToolsCommand { } -Verifiable -ParameterFilter {
                $WebSocketUrl -eq 'ws://purview-browser' -and
                $Method -eq 'Browser.close'
            }

            Stop-PurviewBrowserProcess -Process $process -BrowserWebSocketUrl 'ws://purview-browser'

            Should -InvokeVerifiable
        }
    }
}
