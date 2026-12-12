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
                    Session = $WebSession
                    Dictionary = $WebSession.Headers
                    Headers = [Collections.Generic.Dictionary[string,string]]::new($WebSession.Headers, $WebSession.Headers.psbase.Comparer)
                    Proxy = $WebSession.Proxy
                    Retries = $WebSession.MaximumRetryCount
                })
                if ($Headers['x-fail']) { throw 'synthetic dispatch failure' }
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
            if ($Fail) { $first | Should -Throw '*synthetic dispatch failure*' }
            else { & $first | Should -Be 'ok' }
            [object]::ReferenceEquals($original, $session.Headers) | Should -BeTrue
            $session.UserAgent | Should -BeExactly 'original-agent'
            Invoke-PurviewRestMethod -WebSession $session -Path '/di/second' | Should -Be 'ok'
            $script:fixtureRequests.Count | Should -Be 2
            $script:fixtureRequests[0].Headers['tenantid'] | Should -BeExactly 'selected'
            $script:fixtureRequests[0].Headers['x-tid'] | Should -BeExactly 'caller'
            foreach ($request in $script:fixtureRequests) {
                [object]::ReferenceEquals($session, $request.Session) | Should -BeTrue
                [object]::ReferenceEquals($original, $request.Dictionary) | Should -BeFalse
                [object]::ReferenceEquals($proxy, $request.Proxy) | Should -BeTrue
                $request.Retries | Should -Be 3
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

    It 'keeps a failed active override out of the subsequent home refresh' {
        InModuleScope PurviewInternals {
            $session = $script:purviewPortalSession
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture', '/', 'purview.microsoft.com'))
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
                Should -Throw '*synthetic dispatch failure*'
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
