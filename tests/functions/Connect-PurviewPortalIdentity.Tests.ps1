Describe 'Purview connection identity' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:priorSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:priorHeaders = @{ tenantid = '22222222-2222-2222-2222-222222222222' }
            $script:priorConnection = [pscustomobject]@{
                TenantId = $script:priorHeaders.tenantid
                ClientPackageVersion = 'prior package'
            }
            $script:priorTokenCache = @{ marker = 'prior cache' }
            $script:purviewPortalSession = $script:priorSession
            $script:purviewPortalHeaders = $script:priorHeaders
            $script:purviewPortalConnection = $script:priorConnection
            $script:purviewAccessTokenCache = $script:priorTokenCache
            $script:account = 'expected@example.test'
            $script:tenant = '11111111-1111-1111-1111-111111111111'
            $script:probeHeaders = @()
            $script:debugProbeSettings = @()

            Mock Invoke-PurviewBrowserAuthentication {
                [pscustomobject]@{
                    SccAuthCookieValue = 'offline-scc'
                    Cookies = @(
                        [pscustomobject]@{ name = 'sccauth'; value = 'offline-scc'; domain = '.purview.microsoft.com'; path = '/' }
                        [pscustomobject]@{ name = 'XSRF-TOKEN'; value = 'offline-xsrf'; domain = '.purview.microsoft.com'; path = '/' }
                    )
                }
            }
            Mock Invoke-WebRequest {
                [object]::ReferenceEquals($script:purviewPortalConnection, $script:priorConnection) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalSession, $script:priorSession) | Should -BeTrue
                [object]::ReferenceEquals($WebSession, $script:priorSession) | Should -BeFalse
                $script:probeHeaders += $Headers
                $script:debugProbeSettings += [bool]$Debug
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = if ($Uri -like '*/getToken?*') { '{"Token":"offline-token-marker"}' } else { '{}' }
                }
            }
            Mock Get-PurviewJwtTokenDetail {
                [pscustomobject]@{ Username = @($script:account); TenantId = $script:tenant }
            }
        }
    }

    It 'keeps the Browser, Manual, and WebSession sets with optional expectations' {
        $command = Get-Command Connect-PurviewPortal
        $command.DefaultParameterSet | Should -Be 'Browser'
        @($command.ParameterSets).Count | Should -Be 3
        foreach ($set in $command.ParameterSets) {
            $set.Name | Should -BeIn @('Browser', 'Manual', 'WebSession')
            foreach ($name in 'ExpectedUsername', 'ExpectedTenantId') {
                $parameter = $set.Parameters | Where-Object Name -eq $name
                $parameter | Should -Not -BeNullOrEmpty
                $parameter.IsMandatory | Should -BeFalse
            }
        }
    }

    It 'verifies the selected account independently of the login hint and publishes only after validation' {
        InModuleScope PurviewInternals {
            $connection = Connect-PurviewPortal -Username 'hint@example.test' -ExpectedUsername 'EXPECTED@example.test' -ExpectedTenantId $script:tenant -Debug
            $connection.Username | Should -Be 'expected@example.test'
            $connection.TenantId | Should -Be $script:tenant
            $connection.Validated | Should -BeTrue
            [object]::ReferenceEquals((Get-PurviewConnection), $connection) | Should -BeTrue
            $script:purviewPortalHeaders.tenantid | Should -Be $script:tenant
            $script:purviewAccessTokenCache.Count | Should -Be 0
            $script:probeHeaders.Count | Should -Be 3
            foreach ($headers in $script:probeHeaders) {
                $headers.ContainsKey('tenantid') | Should -BeFalse
                $headers.ContainsKey('x-clientpkgversion') | Should -BeFalse
            }
            $script:debugProbeSettings | Should -Not -Contain $true
            Should -Invoke Invoke-PurviewBrowserAuthentication -Times 1 -Exactly -ParameterFilter { $Username -eq 'hint@example.test' }
        }
    }

    It 'rejects a <Case> and preserves the active connection' -ForEach @(
        @{ Case = 'different account'; Account = 'wrong@example.test'; Tenant = '11111111-1111-1111-1111-111111111111'; ErrorId = 'PurviewConnectionIdentityMismatch' }
        @{ Case = 'different tenant despite the tenant routing hint'; Account = 'expected@example.test'; Tenant = '33333333-3333-3333-3333-333333333333'; ErrorId = 'PurviewConnectionIdentityMismatch' }
        @{ Case = 'missing tenant evidence'; Account = 'expected@example.test'; Tenant = ''; ErrorId = 'PurviewConnectionIdentityUnavailable' }
        @{ Case = 'missing account evidence'; Account = ''; Tenant = '11111111-1111-1111-1111-111111111111'; ErrorId = 'PurviewConnectionIdentityUnavailable' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ActualAccount = $Account; ActualTenant = $Tenant; ErrorId = $ErrorId } {
            param($ActualAccount, $ActualTenant, $ErrorId)
            $script:account = $ActualAccount
            $script:tenant = $ActualTenant
            $intendedTenant = '11111111-1111-1111-1111-111111111111'
            $outcome = try {
                Connect-PurviewPortal -ExpectedUsername 'expected@example.test' -ExpectedTenantId $intendedTenant -TenantId $intendedTenant -ErrorAction SilentlyContinue
            }
            catch {
                $_
            }
            $outcome | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $outcome.FullyQualifiedErrorId.Split(',')[0] | Should -Be $ErrorId
            $outcome.TargetObject | Should -BeNullOrEmpty
            $outcome.Exception.Message | Should -Not -Match 'example\.test|[0-9a-f-]{36}'
            [object]::ReferenceEquals($script:purviewPortalSession, $script:priorSession) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewPortalHeaders, $script:priorHeaders) | Should -BeTrue
            [object]::ReferenceEquals((Get-PurviewConnection), $script:priorConnection) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewAccessTokenCache, $script:priorTokenCache) | Should -BeTrue
            $script:probeHeaders[2].tenantid | Should -Be $intendedTenant
            Should -Invoke Invoke-PurviewBrowserAuthentication -Times 1 -Exactly
            Should -Invoke Invoke-WebRequest -Times 3 -Exactly
        }
    }

    It 'rejects incompatible expectations before browser launch or portal requests' {
        InModuleScope PurviewInternals {
            $parameters = @{ ExpectedUsername = 'expected@example.test'; ExpectedTenantId = $script:tenant }
            { Connect-PurviewPortal @parameters -SkipValidation } | Should -Throw '*Remove -SkipValidation*'
            { Connect-PurviewPortalByBrowser -ExpectedUsername 'expected@example.test' } | Should -Throw '*Supply both*'
            { Connect-PurviewPortal @parameters -TenantId '33333333-3333-3333-3333-333333333333' } | Should -Throw '*omit the tenant routing hint*'
            Should -Invoke Invoke-PurviewBrowserAuthentication -Times 0 -Exactly
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'checks Manual mode against the same evidence' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'offline-xsrf', '/', 'purview.microsoft.com'))
                [pscustomobject]@{ StatusCode = 200 }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $connection = Connect-PurviewPortal -SccAuth 'offline-scc' -ExpectedUsername $script:account -ExpectedTenantId $script:tenant
            $connection.Username | Should -Be $script:account
            $connection.TenantId | Should -Be $script:tenant
            Should -Invoke Invoke-PurviewBrowserAuthentication -Times 0 -Exactly
            Should -Invoke Invoke-WebRequest -Times 4 -Exactly
        }
    }

    It 'rejects revalidation of the active WebSession before changing it' {
        InModuleScope PurviewInternals {
            { Connect-PurviewPortal -WebSession $script:priorSession -ExpectedUsername $script:account -ExpectedTenantId $script:tenant } |
                Should -Throw '*Use a separate WebSession*'
            [object]::ReferenceEquals((Get-PurviewConnection), $script:priorConnection) | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'reports a fixed validation error when a required probe fails' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw 'synthetic-private-transport-details' }
            $failure = try {
                Connect-PurviewPortal -ExpectedUsername $script:account -ExpectedTenantId $script:tenant
            }
            catch {
                $_
            }
            $failure.FullyQualifiedErrorId.Split(',')[0] | Should -Be 'PurviewConnectionValidationFailed'
            $failure.Exception.Message | Should -Match 'CachedRoles'
            $failure.Exception.Message | Should -Not -Match 'synthetic-private-transport-details'
            [object]::ReferenceEquals((Get-PurviewConnection), $script:priorConnection) | Should -BeTrue
        }
    }

    It 'accepts a caller-supplied WebSession with matching identity and keeps SkipValidation opt-in behavior' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'offline-scc', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'offline-xsrf', '/', 'purview.microsoft.com'))

            (Connect-PurviewPortal -WebSession $session -ExpectedUsername $script:account -ExpectedTenantId $script:tenant).Source | Should -Be 'WebSession'
            $unverified = Connect-PurviewPortal -WebSession $session -TenantId $script:tenant -SkipValidation
            $unverified.Validated | Should -BeFalse
            $unverified.TenantId | Should -Be $script:tenant
            Should -Invoke Invoke-WebRequest -Times 3 -Exactly
        }
    }
}
