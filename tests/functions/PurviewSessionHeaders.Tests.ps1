Describe 'Reusable session header isolation' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'active' }
            $script:purviewPortalHeaders = @{ tenantid = 'active'; 'x-tid' = 'active' }
            $script:fixtureSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:fixtureSession.UserAgent = 'original-agent'
            $script:fixtureSession.MaximumRetryCount = 3
            $script:fixtureSession.Proxy = [Net.WebProxy]::new('http://127.0.0.1:1')
            $script:fixtureSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            $script:fixtureRequests = [Collections.Generic.List[object]]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                foreach ($entry in $Headers.GetEnumerator()) {
                    $WebSession.Headers[$entry.Key] = [string]$entry.Value
                }
                if ($Headers['User-Agent']) { $WebSession.UserAgent = $Headers['User-Agent'] }
                $script:fixtureRequests.Add([pscustomobject]@{
                    Uri = [uri]$Uri
                    Method = $Method
                    Body = $Body
                    Session = $WebSession
                    Dictionary = $WebSession.Headers
                    Headers = [Collections.Generic.Dictionary[string,string]]::new($WebSession.Headers, $WebSession.Headers.psbase.Comparer)
                    Proxy = $WebSession.Proxy
                    Retries = $WebSession.MaximumRetryCount
                })
                if ($Headers['x-fail']) { throw 'synthetic dispatch failure' }
                if (([uri]$Uri).AbsolutePath -eq '/apiproxy/di/find/AdaptiveScope') {
                    return [pscustomobject]@{
                        StatusCode = 200
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"ResultData":[{"Name":"fixture","ImmutableId":"scope-id"}]}'
                    }
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = 'ok' }
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:fixtureSession.Dispose()
            $script:purviewPortalSession.Dispose()
            $script:fixtureSession = $script:fixtureRequests = $null
            $script:purviewPortalSession = $script:purviewPortalConnection = $script:purviewPortalHeaders = $null
        }
    }

    It 'restores shared defaults after <Surface> with failure=<Fail>' -ForEach @(
        @{ Surface = 'Portal'; Fail = $false }
        @{ Surface = 'Portal'; Fail = $true }
        @{ Surface = 'Proxy'; Fail = $false }
        @{ Surface = 'Proxy'; Fail = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Surface = $Surface; Fail = $Fail } {
            $session = $script:fixtureSession
            $proxy = $session.Proxy
            $original = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $original['TenantId'] = $original['X-Tid'] = 'active'
            $original['X-Custom'] = 'upper'
            $original['x-custom'] = 'lower'
            $session.Headers = $script:purviewPortalSession.Headers = $original
            $headers = @{ 'X-Tid' = 'caller'; 'User-Agent' = 'once'; 'x-extra' = 'once' }
            if ($Fail) { $headers['x-fail'] = 'yes' }
            $first = { Invoke-PurviewRestMethod -WebSession $session -Surface $Surface -Path '/di/first' -TenantId selected -Headers $headers }
            if ($Fail) {
                $diagnostic = if ($Surface -eq 'Proxy') { '*Purview apiproxy request failed for Get.*' } else { 'Purview portal request failed for Get.' }
                $first | Should -Throw $diagnostic
            }
            else { & $first | Should -Be 'ok' }
            [object]::ReferenceEquals($original, $session.Headers) | Should -BeTrue
            $session.UserAgent | Should -BeExactly 'original-agent'
            $session.MaximumRetryCount | Should -Be 3
            Invoke-PurviewRestMethod -WebSession $session -Path '/di/second' | Should -Be 'ok'
            $script:fixtureRequests.Count | Should -Be 2
            $script:fixtureRequests[0].Headers['tenantid'] | Should -BeExactly 'selected'
            $script:fixtureRequests[0].Headers['x-tid'] | Should -BeExactly 'caller'
            foreach ($request in $script:fixtureRequests) {
                [object]::ReferenceEquals($session, $request.Session) | Should -BeTrue
                [object]::ReferenceEquals($original, $request.Dictionary) | Should -BeFalse
                [object]::ReferenceEquals($proxy, $request.Proxy) | Should -BeTrue
                $request.Retries | Should -Be 0
                $request.Headers['X-Custom'] | Should -BeExactly 'upper'
                $request.Headers['x-custom'] | Should -BeExactly 'lower'
            }
            foreach ($name in 'tenantid', 'x-tid', 'x-extra', 'User-Agent') {
                $script:fixtureRequests[1].Headers.Keys | Should -Not -Contain $name
            }
            [object]::ReferenceEquals($original, $script:purviewPortalSession.Headers) | Should -BeTrue
            [object]::ReferenceEquals($original, $session.Headers) | Should -BeTrue
            $original.Count | Should -Be 4
            $original['TenantId'] | Should -Be 'active'
            $original['X-Tid'] | Should -Be 'active'
        }
    }

    It 'keeps independent session defaults across Page and Admin dispatch' {
        InModuleScope PurviewInternals {
            $session = $script:fixtureSession
            $session.Headers['x-tid'] = 'original'
            $null = Invoke-PurviewPageRequest -WebSession $session -Path '/fixture' -Headers @{ 'x-tid' = 'page' }
            $null = Invoke-PurviewAdminApiCommand -WebSession $session -TenantId admin -CmdletName Get-PolicyConfig -RefererPath '/' -ClientPage fixture
            $null = Invoke-PurviewRestMethod -WebSession $session -Path '/api/fixture'
            ($script:fixtureRequests | ForEach-Object { $_.Headers['x-tid'] }) -join ',' | Should -Be 'page,admin,original'
            $session.Headers.Count | Should -Be 1
        }
    }

    Context 'active Admin tenant routing' {
        BeforeEach {
            InModuleScope PurviewInternals {
                $session = $script:purviewPortalSession
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
                $session.Headers['TenantId'] = $session.Headers['X-Tid'] = 'active'
                $session.Headers['x-custom'] = 'persistent'
                $script:fixtureDefaults = $session.Headers
            }
        }

        AfterEach {
            InModuleScope PurviewInternals {
                [object]::ReferenceEquals($script:purviewPortalSession.Headers, $script:fixtureDefaults) | Should -BeTrue
                $script:fixtureDefaults.Count | Should -Be 3
                $script:fixtureDefaults['tenantid'] | Should -BeExactly 'active'
                $script:fixtureDefaults['x-tid'] | Should -BeExactly 'active'
                $script:fixtureDefaults['x-custom'] | Should -BeExactly 'persistent'
                $script:purviewPortalConnection.TenantId | Should -BeExactly 'active'
                $script:purviewPortalHeaders['tenantid'] | Should -BeExactly 'active'
                $script:purviewPortalHeaders['x-tid'] | Should -BeExactly 'active'
                $script:fixtureDefaults = $null
            }
        }

        It 'routes a direct create with <Case>' -ForEach @(
            @{ Case = 'no override'; Options = @{}; Expected = 'active' }
            @{ Case = 'the active tenant'; Options = @{ TenantId = 'active' }; Expected = 'active' }
            @{ Case = 'a different tenant'; Options = @{ TenantId = 'selected' }; Expected = 'selected' }
        ) {
            InModuleScope PurviewInternals -Parameters @{ Options = $Options; Expected = $Expected } {
                New-PurviewAdaptiveScope -Name fixture -RawQuery 'Department -eq "Fixture"' -Confirm:$false @Options
                $script:fixtureRequests.Count | Should -Be 1
                $write = $script:fixtureRequests[0]
                $write.Method | Should -Be 'Post'
                $write.Uri.AbsoluteUri | Should -BeExactly "https://purview.microsoft.com/apiproxy/admin/Beta/$Expected/InvokeCommand"
                $write.Headers['x-tid'] | Should -BeExactly $Expected
                $write.Headers.ContainsKey('tenantid') | Should -BeFalse
                $write.Headers['x-custom'] | Should -BeExactly 'persistent'
                ($write.Body | ConvertFrom-Json).CmdletInput.CmdletName | Should -BeExactly 'New-AdaptiveScope'
            }
        }

        It 'uses the selected tenant for the adaptive scope lookup and subsequent remove' {
            InModuleScope PurviewInternals {
                Remove-PurviewAdaptiveScope -Identity scope-id -TenantId selected -Confirm:$false
                $script:fixtureRequests.Count | Should -Be 2
                $read, $write = $script:fixtureRequests
                $read.Method | Should -Be 'Get'
                $read.Uri.AbsoluteUri | Should -BeExactly 'https://purview.microsoft.com/apiproxy/di/find/AdaptiveScope?tenantid=selected'
                $read.Headers['tenantid'] | Should -BeExactly 'selected'
                $read.Headers['x-tid'] | Should -BeExactly 'selected'
                $write.Method | Should -Be 'Post'
                $write.Uri.AbsoluteUri | Should -BeExactly 'https://purview.microsoft.com/apiproxy/admin/Beta/selected/InvokeCommand'
                $write.Headers['x-tid'] | Should -BeExactly 'selected'
                $write.Headers.ContainsKey('tenantid') | Should -BeFalse
                $command = ($write.Body | ConvertFrom-Json).CmdletInput
                $command.CmdletName | Should -BeExactly 'Remove-AdaptiveScope'
                $command.Parameters.Identity | Should -BeExactly 'fixture'
            }
        }

        It 'keeps explicit Admin header overrides independent of the URL tenant' {
            InModuleScope PurviewInternals {
                $null = Invoke-PurviewAdminApiCommand -TenantId selected -CmdletName Get-PolicyConfig -RefererPath '/' -ClientPage fixture -AdditionalHeaders @{
                    'TenantId' = 'caller-tenant'
                    'X-Tid' = 'caller-x-tid'
                }
                $script:fixtureRequests.Count | Should -Be 1
                $read = $script:fixtureRequests[0]
                $read.Uri.AbsoluteUri | Should -BeExactly 'https://purview.microsoft.com/apiproxy/admin/Beta/selected/InvokeCommand'
                $read.Headers['tenantid'] | Should -BeExactly 'caller-tenant'
                $read.Headers['x-tid'] | Should -BeExactly 'caller-x-tid'
            }
        }
    }

    It 'keeps a failed active override out of the subsequent home refresh' {
        InModuleScope PurviewInternals {
            $session = $script:purviewPortalSession
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            $session.Headers['tenantid'] = $session.Headers['x-tid'] = 'active'
            $session.Headers['Referer'] = 'original'
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId = 'active'
                Username = 'fixture'
                ClientVersion = '1.0.0.1'
                RefreshedAt = Get-Date
                SupportsProxyTenantInjection = $true
            }
            { Invoke-PurviewRestMethod -WebSession $session -Path '/di/first' -TenantId once -Headers @{ 'x-fail' = 'yes' } } |
                Should -Throw '*Purview apiproxy request failed for Get.*'
            $null = Update-PurviewConnectionSettings
            $script:fixtureRequests.Count | Should -Be 2
            $script:fixtureRequests[0].Headers['tenantid'] | Should -Be 'once'
            $script:fixtureRequests[1].Headers['tenantid'] | Should -Be 'active'
            $script:fixtureRequests[1].Headers['x-tid'] | Should -Be 'active'
            $script:fixtureRequests[1].Headers['Referer'] | Should -Be 'https://purview.microsoft.com/'
            $session.Headers['Referer'] | Should -Be 'original'
            $session.Headers.Count | Should -Be 3
        }
    }

    It 'leaves the replacement connection on the same session intact' {
        InModuleScope PurviewInternals {
            $session = $script:purviewPortalSession
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            Mock Invoke-WebRequest {
                $WebSession.Headers['tenantid'] = $Headers.tenantid
                $null = Connect-PurviewPortal -WebSession $WebSession -SkipValidation -TenantId replacement -UserAgent replacement-agent
                throw 'synthetic failure after replacement'
            }
            { Invoke-PurviewRestMethod -WebSession $session -Path '/api/example' -TenantId once } | Should -Throw '*connection changed*'
            $session.Headers['tenantid'] | Should -Be 'replacement'
            $session.Headers['x-tid'] | Should -Be 'replacement'
            $session.UserAgent | Should -Be 'replacement-agent'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }
    }
}
