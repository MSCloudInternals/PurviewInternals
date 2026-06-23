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

    It 'retries with a temporary private profile when the initial DevTools endpoint does not appear' {
        InModuleScope PurviewInternals {
            $script:launchArgumentSets = @()
            $script:nextProcessId = 100

            Mock Resolve-PurviewBrowserPath { 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
            Mock Get-PurviewBrowserDefaultProfilePath { 'C:\PurviewBrowserProfile' }
            Mock Test-Path { $false }
            Mock New-Item { }
            Mock Remove-Item { }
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

            $result = Invoke-PurviewBrowserAuthentication -TimeoutSeconds 30

            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
            $result.Cookies.Count | Should -Be 1
            $result.Cookies[0].name | Should -Be 'sccauth'
            $script:launchArgumentSets.Count | Should -Be 2
            ($script:launchArgumentSets[0] -join ' ') | Should -Match '--user-data-dir=C:\\PurviewBrowserProfile'
            $script:launchArgumentSets[1] | Should -Contain '--inprivate'
            ($script:launchArgumentSets[1] -join ' ') | Should -Match 'PurviewInternals-Browser-Retry-'
        }
    }

    It 'keeps polling when the starter process exits but DevTools stays reachable' {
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

            $result = Invoke-PurviewBrowserAuthentication -TimeoutSeconds 30
            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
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
