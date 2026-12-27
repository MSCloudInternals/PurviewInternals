Describe 'Connect-PurviewPortalBySSO' {
    BeforeEach {
        Mock Connect-PurviewBrowserSession -ModuleName PurviewInternals {
            [pscustomobject]@{ AuthFlow = 'MockSSO' }
        }
    }

    It 'exports one parameter set matching the SSO set apart from its selector' {
        $wrapper = Get-Command Connect-PurviewPortalBySSO -Module PurviewInternals
        $portal = Get-Command Connect-PurviewPortal -Module PurviewInternals
        $ssoSet = $portal.ParameterSets | Where-Object Name -eq 'SSO'
        $expected = $ssoSet.Parameters | Where-Object Name -ne 'SSO'

        $wrapper.ParameterSets.Count | Should -Be 1
        $wrapper.ParameterSets[0].Parameters.Name | Sort-Object | Should -Be ($expected.Name | Sort-Object)
        foreach ($parameter in $wrapper.ParameterSets[0].Parameters) {
            $matching = $expected | Where-Object Name -eq $parameter.Name
            $parameter.ParameterType | Should -Be $matching.ParameterType
            $parameter.IsMandatory | Should -Be $matching.IsMandatory
        }
    }

    It 'selects SSO, forwards all explicit options, and returns the connection' {
        $options = @{
            TenantId = '11111111-2222-3333-4444-555555555555'
            Visible = $true
            TimeoutSeconds = 123
            BrowserPath = 'fixture-browser'
            ProfilePath = 'fixture-profile'
            UserAgent = 'ExampleClient/1.0'
        }

        (Connect-PurviewPortalBySSO @options).AuthFlow | Should -Be 'MockSSO'

        Should -Invoke Connect-PurviewBrowserSession -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Launch.SSO -eq $true -and $Launch.Visible -eq $true -and
            $TenantId -eq '11111111-2222-3333-4444-555555555555' -and $Launch.SsoTenantId -eq $TenantId -and
            $Launch.TimeoutSeconds -eq 123 -and $Launch.BrowserPath -eq 'fixture-browser' -and
            $Launch.ProfilePath -eq 'fixture-profile' -and
            $Launch.UserAgent -eq 'ExampleClient/1.0' -and $UserAgent -eq 'ExampleClient/1.0'
        }
    }

    It 'preserves the SSO default timeout with Visible set to <Visible>' -ForEach @(
        @{ Visible = $false; ExpectedTimeout = 30 }
        @{ Visible = $true; ExpectedTimeout = 180 }
    ) {
        $options = @{}
        if ($Visible) { $options.Visible = $true }
        $null = Connect-PurviewPortalBySSO @options

        Should -Invoke Connect-PurviewBrowserSession -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Launch.SSO -eq $true -and [bool]$Launch.Visible -eq $Visible -and
            $Launch.TimeoutSeconds -eq $ExpectedTimeout -and [string]::IsNullOrEmpty($TenantId)
        }
    }

    It 'rejects invalid tenant ID <InvalidTenant> before browser setup' -ForEach @(
        @{ InvalidTenant = 'invalid' }
        @{ InvalidTenant = '00000000-0000-0000-0000-000000000000' }
        @{ InvalidTenant = '' }
    ) {
        { Connect-PurviewPortalBySSO -TenantId $InvalidTenant } | Should -Throw '*nonempty tenant GUID*'
        Should -Invoke Connect-PurviewBrowserSession -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects timeout <InvalidTimeout> before browser setup' -ForEach @(
        @{ InvalidTimeout = 29 }
        @{ InvalidTimeout = 1801 }
    ) {
        { Connect-PurviewPortalBySSO -TimeoutSeconds $InvalidTimeout } |
            Should -Throw -ErrorId 'ParameterArgumentValidationError,Connect-PurviewPortalBySSO'
        Should -Invoke Connect-PurviewBrowserSession -ModuleName PurviewInternals -Exactly -Times 0
    }
}

Describe 'Dedicated Purview browser SSO' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $null = Disconnect-PurviewPortal
            $script:ssoRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString())
            $script:ssoBrowser = Join-Path $TestDrive 'synthetic browser'
            $script:ssoTenant = '11111111-2222-3333-4444-555555555555'
            $script:ssoOptions = @{ SSO = $true; Visible = $true; TenantId = $script:ssoTenant; BrowserPath = $script:ssoBrowser; ProfilePath = $script:ssoRoot }
            $script:ssoTime = 0L
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:ssoTime }
            Mock Start-Sleep { $script:ssoTime += $Milliseconds }
            Mock Resolve-PurviewBrowserPath { $script:ssoBrowser }
            Mock Get-PurviewBrowserDefaultProfilePath { throw 'Unexpected profile lookup' }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-PurviewBrowserProcess {
                $script:ssoArguments = $ArgumentList
                [pscustomobject]@{ Id = 42 }
            }
            Mock Stop-PurviewBrowserProcess {}
            Mock Get-PurviewBrowserCdpVersion {
                $script:ssoDeadline = $DeadlineMilliseconds
                @{ webSocketDebuggerUrl = 'ws://fixture' }
            }
            Mock Get-PurviewBrowserPreferredTargetContext {
                @{ Type = 'page'; Url = 'https://purview.microsoft.com/'; WebSocketUrl = 'ws://fixture/page' }
            }
            Mock Get-PurviewBrowserCookieJar {
                foreach ($name in 'sccauth', 'XSRF-TOKEN') {
                    [pscustomobject]@{ name = $name; value = 'synthetic'; domain = 'purview.microsoft.com'; path = '/' }
                }
            }
            Mock Invoke-PurviewSessionWebRequest { throw 'Unexpected transport' }
            Mock Invoke-WebRequest { throw 'Unexpected wire request' }
            Mock Invoke-PurviewPortalRequest {
                if ($Path -eq '/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F') {
                    $script:brokerCandidate = $WebSession
                    return @{ Token = 'fixture-opaque-graph' }
                }
                [pscustomobject]@{ StatusCode = 200 }
            }
            Mock Invoke-RestMethod {
                $script:beforeGraph = $script:purviewPortalSession
                $script:brokerTokenUsed = [Net.NetworkCredential]::new('', $Token).Password -ceq 'fixture-opaque-graph'
                @{ value = @(@{ id = $script:ssoTenant }) }
            }
        }

        AfterEach {
            $null = Disconnect-PurviewPortal
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }

        It 'selects and verifies a tenant through one visible launch' {
            $options = $script:ssoOptions
            $visible = Connect-PurviewPortal @options
            $script:ssoArguments | Should -Not -Contain '--headless=new'
            $script:ssoArguments | Should -Contain "--user-data-dir=$script:ssoRoot"
            $script:ssoArguments[-1] | Should -Be "https://purview.microsoft.com/?tid=$script:ssoTenant"
            $script:ssoDeadline | Should -Be 180000
            $visible.AuthFlow | Should -Be 'BrowserSsoVisible'
            $visible.Source | Should -Be 'BrowserCookies'
            $visible.Validated | Should -BeTrue
            $visible.HasRetainedBrowserProfile | Should -BeTrue
            $script:beforeGraph | Should -BeNullOrEmpty
            $script:brokerTokenUsed | Should -BeTrue
            [object]::ReferenceEquals($script:brokerCandidate, $script:purviewPortalSession) | Should -BeTrue
            (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Verified'
            (Get-PurviewConnection -Status).AccountVerification | Should -Be 'Unknown'
            Should -Invoke Invoke-RestMethod -Exactly -Times 1 -ParameterFilter {
                $Uri -ceq 'https://graph.microsoft.com/v1.0/organization?$select=id' -and
                $Authentication -eq 'Bearer' -and $Token -is [securestring] -and
                $MaximumRedirection -eq 0 -and -not $WebSession -and -not $Headers
            }
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 3 -ParameterFilter {
                $ValidationHeaders.tenantid -eq $script:ssoTenant -and $ValidationHeaders.'x-tid' -eq $script:ssoTenant
            }
            $visible.TenantId = 'modified copy'
            $script:purviewPortalConnection.TenantId | Should -Be $script:ssoTenant
            Should -Invoke Stop-PurviewBrowserProcess -Exactly -Times 1
        }

        It 'uses a warm profile headlessly and resolves its tenant through Graph' {
            $lease = Open-PurviewSsoProfile -Path $script:ssoRoot
            $lease.Dispose()
            $connection = Connect-PurviewPortal -SSO -BrowserPath $script:ssoBrowser -ProfilePath $script:ssoRoot
            $script:ssoArguments | Should -Contain '--headless=new'
            $script:ssoArguments[-1] | Should -Be 'https://purview.microsoft.com/'
            $script:ssoDeadline | Should -Be 30000
            $connection.TenantId | Should -Be $script:ssoTenant
            $connection.AuthFlow | Should -Be 'BrowserSsoHeadless'
            (Get-PurviewConnection -Status).HasRetainedBrowserProfile | Should -BeTrue
            (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Verified'
        }

        It 'guides a cold headless session to visible sign-in' {
            Mock Get-PurviewBrowserCookieJar {}
            { Connect-PurviewPortal -SSO -BrowserPath $script:ssoBrowser -ProfilePath $script:ssoRoot -TimeoutSeconds 30 } |
                Should -Throw '*-SSO -Visible*'
        }

        It 'discovers the Graph tenant in a visible session without tenant routing' {
            $connection = Connect-PurviewPortal -SSO -Visible -BrowserPath $script:ssoBrowser -ProfilePath $script:ssoRoot
            $connection.TenantId | Should -Be $script:ssoTenant
            $connection.AuthFlow | Should -Be 'BrowserSsoVisible'
            $script:ssoArguments[-1] | Should -Be 'https://purview.microsoft.com/'
        }

        It 'waits for the portal rather than bootstrapping ESTS-only state' {
            Mock Get-PurviewBrowserCookieJar {
                @{ domain = 'login.microsoftonline.com'; name = 'ESTSAUTHPERSISTENT'; value = 'fixture'; path = '/' }
            }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options -TimeoutSeconds 30 } | Should -Throw '*timed out*'
            Should -Invoke Invoke-PurviewSessionWebRequest -Times 0 -Exactly
            Should -Invoke Invoke-PurviewPortalRequest -Times 0 -Exactly
        }

        It 'rejects <Case> before publication with a fixed error and preserves the prior connection' -ForEach @(
            @{ Case = 'broker failure'; NoGraph = $true }
            @{ Case = 'broker changed cookie'; NoGraph = $true }
            @{ Case = 'missing token'; NoGraph = $true }
            @{ Case = 'blank token'; NoGraph = $true }
            @{ Case = 'array token'; NoGraph = $true }
            @{ Case = 'Graph failure' }
            @{ Case = 'missing organization' }
            @{ Case = 'scalar collection' }
            @{ Case = 'partial collection' }
            @{ Case = 'missing ID' }
            @{ Case = 'multiple organizations' }
            @{ Case = 'malformed ID' }
            @{ Case = 'array ID' }
            @{ Case = 'empty GUID' }
            @{ Case = 'tenant mismatch' }
            @{ Case = 'changed candidate cookie' }
        ) {
            $options = $script:ssoOptions
            $null = Connect-PurviewPortal -ProfilePath ($script:ssoRoot + '-prior') -BrowserPath $script:ssoBrowser -SkipValidation
            $script:purviewConnectionIdentity = @{ marker = 'prior' }
            $script:purviewAccessTokenCache = @{ marker = 'prior' }
            $script:purviewAccessTokenCacheFingerprint = 'prior'
            $script:purviewTenantDiscoveryRetry = @{ marker = 'prior' }
            $prior = @{}
            foreach ($name in 'purviewPortalConnection', 'purviewPortalSession', 'purviewPortalHeaders',
                'purviewRetainedBrowserProfile', 'purviewConnectionRevision', 'purviewConnectionIdentity',
                'purviewAccessTokenCache', 'purviewAccessTokenCacheFingerprint', 'purviewTenantDiscoveryRetry') {
                $prior[$name] = Get-Variable -Scope Script -Name $name -ValueOnly
            }
            $script:scenario = $Case
            Mock Invoke-PurviewPortalRequest -ParameterFilter { $Path -like '/api/Auth/getToken*' } {
                $script:brokerCandidate = $WebSession
                switch ($script:scenario) {
                    'broker failure' { throw 'private-broker-fixture' }
                    'broker changed cookie' {
                        $WebSession.Cookies.Add([Net.Cookie]::new('sccauth', 'rotated', '/', 'purview.microsoft.com'))
                    }
                    'missing token' { return @{} }
                    'blank token' { return @{ Token = ' ' } }
                    'array token' { return @{ Token = @('private-token-fixture') } }
                }
                @{ Token = 'private-token-fixture' }
            }
            Mock Get-PurviewJwtTokenDetail { @{ TenantId = $script:ssoTenant } }
            Mock Invoke-RestMethod {
                $row = @{ id = $script:ssoTenant }
                switch ($script:scenario) {
                    'Graph failure' { throw 'private-graph-fixture' }
                    'missing organization' { return @{ value = @() } }
                    'scalar collection' { return @{ value = $row } }
                    'partial collection' { return @{ value = @($row); '@odata.nextLink' = 'fixture' } }
                    'missing ID' { return @{ value = @(@{}) } }
                    'multiple organizations' { return @{ value = @($row, $row) } }
                    'malformed ID' { $row.id = 'private-id-fixture' }
                    'array ID' { $row.id = @($script:ssoTenant) }
                    'empty GUID' { $row.id = [guid]::Empty.ToString() }
                    'tenant mismatch' { $row.id = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' }
                    'changed candidate cookie' {
                        $script:brokerCandidate.Cookies.Add([Net.Cookie]::new('sccauth', 'rotated', '/', 'purview.microsoft.com'))
                    }
                }
                @{ value = @($row) }
            }
            $failure = $null
            $emitted = @()
            try {
                $emitted = @(Connect-PurviewPortal @options -ErrorVariable captured -Verbose -Debug *>&1)
            }
            catch { $failure = $_ }
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewConnectionValidationFailed*'
            $failure.Exception.Message | Should -BeExactly 'Purview connection validation failed at ResourceTenant. Reconnect and try again.'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            $failure.TargetObject | Should -BeNullOrEmpty
            (@($emitted) + @($captured) + @($global:Error) -join ' ') | Should -Not -Match 'private-(broker|graph|token|id)-fixture'
            [object]::ReferenceEquals($script:brokerCandidate, $prior.purviewPortalSession) | Should -BeFalse
            foreach ($name in $prior.Keys) {
                [object]::ReferenceEquals($prior[$name], (Get-Variable -Scope Script -Name $name -ValueOnly)) | Should -BeTrue -Because $name
            }
            $script:purviewAccessTokenCache.marker | Should -Be 'prior'
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 3
            Should -Invoke Invoke-RestMethod -Exactly -Times ([int](-not $NoGraph))
        }

        It 'respects <Change> during <Stage> without restoring the candidate' -ForEach @(
            @{ Stage = 'broker'; Change = 'disconnect' }
            @{ Stage = 'Graph'; Change = 'disconnect' }
            @{ Stage = 'Graph'; Change = 'replacement' }
        ) {
            $script:change = $Change
            if ($Stage -eq 'broker') {
                Mock Invoke-PurviewPortalRequest -ParameterFilter { $Path -like '/api/Auth/getToken*' } {
                    $null = Disconnect-PurviewPortal
                    @{ Token = 'fixture' }
                }
            }
            else {
                Mock Invoke-RestMethod {
                    if ($script:change -eq 'disconnect') { $null = Disconnect-PurviewPortal }
                    else {
                        $newSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                        foreach ($name in 'sccauth', 'XSRF-TOKEN') {
                            $newSession.Cookies.Add([Net.Cookie]::new($name, 'replacement', '/', 'purview.microsoft.com'))
                        }
                        $null = Connect-PurviewPortal -WebSession $newSession -SkipValidation
                    }
                    @{ value = @(@{ id = $script:ssoTenant }) }
                }
            }
            $options = $script:ssoOptions
            $failure = { Connect-PurviewPortal @options } | Should -Throw -PassThru
            if ($Change -eq 'disconnect') {
                $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewPortalDisconnected*'
                $script:purviewPortalConnection | Should -BeNullOrEmpty
            }
            else {
                $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewPortalConnectionChanged*'
                $script:purviewPortalConnection.Source | Should -Be 'WebSession'
            }
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
            Should -Invoke Invoke-RestMethod -Exactly -Times ([int]($Stage -eq 'Graph'))
        }

        It 'keeps ordinary tenant routes and caller-supplied flow labels outside SSO verification' {
            $null = Connect-PurviewPortal -ProfilePath $script:ssoRoot -BrowserPath $script:ssoBrowser -TenantId $script:ssoTenant
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($name in 'sccauth', 'XSRF-TOKEN') {
                $session.Cookies.Add([Net.Cookie]::new($name, 'fixture', '/', 'purview.microsoft.com'))
            }
            $null = Set-PurviewConnectionSettings -WebSession $session -TenantId $script:ssoTenant -AuthFlow BrowserSsoVisible
            Should -Invoke Invoke-RestMethod -Exactly -Times 0
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 6
            (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Unknown'
        }

        It 'refuses unrelated and busy profiles without launching or removing files' {
            $options = $script:ssoOptions
            $null = [IO.Directory]::CreateDirectory($script:ssoRoot)
            $foreign = Join-Path $script:ssoRoot 'Local State'
            [IO.File]::WriteAllText($foreign, 'fixture')
            { Connect-PurviewPortal @options } | Should -Throw '*dedicated profile*'
            [IO.File]::ReadAllText($foreign) | Should -Be 'fixture'
            $options.ProfilePath += '-owned'
            $lease = Open-PurviewSsoProfile -Path $options.ProfilePath
            try { { Connect-PurviewPortal @options } | Should -Throw '*dedicated profile*' }
            finally { $lease.Dispose() }
            [IO.File]::WriteAllText((Join-Path $options.ProfilePath 'SingletonLock'), 'fixture')
            { Connect-PurviewPortal @options } | Should -Throw '*dedicated profile*'
            Should -Invoke Start-PurviewBrowserProcess -Times 0 -Exactly
        }

        It 'times out on unrelated pages without using stale state or private recovery' {
            Mock Get-PurviewBrowserPreferredTargetContext { @{ Type = 'page'; Url = 'https://purview.microsoft.com.invalid/' } }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options -TimeoutSeconds 30 } | Should -Throw '*timed out*'
            Should -Invoke Get-PurviewBrowserCookieJar -Times 0 -Exactly
            Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Invoke-PurviewPortalRequest -Times 0 -Exactly
        }

        It 'preserves the prior session and profile after failed visible validation' {
            $options = $script:ssoOptions
            $null = Connect-PurviewPortal @options
            $prior = $script:purviewPortalSession
            $owner = $script:purviewRetainedBrowserProfile
            Mock Invoke-PurviewPortalRequest { throw 'fixture validation failure' }
            { Connect-PurviewPortal @options } | Should -Throw
            [object]::ReferenceEquals($prior, $script:purviewPortalSession) | Should -BeTrue
            [object]::ReferenceEquals($owner, $script:purviewRetainedBrowserProfile) | Should -BeTrue
            Should -Invoke Stop-PurviewBrowserProcess -Times 2 -Exactly
        }

        It 'never substitutes a temporary profile after a startup error' {
            Mock Get-PurviewBrowserCdpVersion { throw 'fixture startup error' }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options } | Should -Throw '*DevToolsStartup*'
            Should -Invoke Start-PurviewBrowserProcess -Exactly -Times 1
            Should -Invoke Stop-PurviewBrowserProcess -Exactly -Times 1
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
            (Open-PurviewSsoProfile -Path $script:ssoRoot).Dispose()
        }

        It 'does not publish after a disconnect during browser cleanup' {
            Mock Stop-PurviewBrowserProcess { $null = Disconnect-PurviewPortal }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options } | Should -Throw
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
        }

        It 'ignores unrelated cookie domains and non-authentication ESTS state' {
            Mock Get-PurviewBrowserCookieJar {
                @{ domain = 'purview.microsoft.com.invalid'; name = 'sccauth'; value = 'fixture' }
                @{ domain = 'login.microsoftonline.com'; name = 'ESTSState'; value = 'fixture' }
            }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options -TimeoutSeconds 30 } | Should -Throw '*timed out*'
            Should -Invoke Invoke-PurviewSessionWebRequest -Times 0 -Exactly
        }

        It 'keeps stock Browser visible with its original timeout and metadata' {
            $result = Connect-PurviewPortal -ProfilePath $script:ssoRoot -BrowserPath $script:ssoBrowser
            $script:ssoDeadline | Should -Be 300000
            $script:ssoArguments | Should -Not -Contain '--headless=new'
            [IO.File]::Exists((Join-Path $script:ssoRoot '.purview-sso')) | Should -BeFalse
            $result.AuthFlow | Should -Be 'BrowserSignIn'
            $result.Source | Should -Be 'BrowserCookies'
            $result.Validated | Should -BeTrue
        }

        It 'discards pending sign-in evidence when an eligible page becomes unrelated' {
            Mock Get-PurviewBrowserPreferredTargetContext {
                $url = if ($script:ssoTime -eq 2000) { 'https://login.microsoftonline.com/' } else { 'https://unrelated.invalid/' }
                @{ Type = 'page'; Url = $url; WebSocketUrl = 'ws://fixture/page' }
            }
            Mock Get-PurviewBrowserCookieJar {
                @{ domain = 'login.microsoftonline.com'; name = 'ESTSAUTHPERSISTENT'; value = 'fixture'; path = '/' }
            }
            Mock Connect-PurviewAuthArtifactSet { throw 'Stale authentication reached bootstrap' }
            $options = $script:ssoOptions
            { Connect-PurviewPortal @options -TimeoutSeconds 30 } | Should -Throw '*timed out*'
            Should -Invoke Get-PurviewBrowserPreferredTargetContext -Exactly -Times 14
            Should -Invoke Get-PurviewBrowserCookieJar -Exactly -Times 1
            Should -Invoke Connect-PurviewAuthArtifactSet -Exactly -Times 0
            Should -Invoke Invoke-PurviewSessionWebRequest -Exactly -Times 0
            Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
            $script:purviewPortalConnection | Should -BeNullOrEmpty
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
        }

        It 'honors a held SSO lease across Browser, the wrapper and browser-context requests' {
            $options = $script:ssoOptions
            [IO.File]::WriteAllText($script:ssoBrowser, 'fixture')
            $null = Connect-PurviewPortal @options
            $prior = $script:purviewPortalSession
            $lease = Open-PurviewSsoProfile -Path $script:ssoRoot
            try {
                { Connect-PurviewPortal -ProfilePath $script:ssoRoot } | Should -Throw '*dedicated profile*'
                { Connect-PurviewPortalByBrowser -ProfilePath $script:ssoRoot } | Should -Throw '*dedicated profile*'
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/' } | Should -Throw '*busy*'
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/' -ProfilePath $script:ssoRoot } | Should -Throw '*busy*'
                Push-Location -LiteralPath $script:ssoRoot
                try {
                    { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/' -ProfilePath '.' } | Should -Throw '*busy*'
                }
                finally { Pop-Location }
                Should -Invoke Start-PurviewBrowserProcess -Exactly -Times 1
                [object]::ReferenceEquals($prior, $script:purviewPortalSession) | Should -BeTrue
            }
            finally { $lease.Dispose() }
        }

        It 'holds the managed profile until cleanup for both Browser and retained context' {
            [IO.File]::WriteAllText($script:ssoBrowser, 'fixture')
            (Open-PurviewSsoProfile -Path $script:ssoRoot).Dispose()
            $script:blockedAtCleanup = 0
            Mock Stop-PurviewBrowserProcess {
                try { (Open-PurviewSsoProfile -Path $script:ssoRoot).Dispose() }
                catch { $script:blockedAtCleanup++ }
            }
            Mock Invoke-PurviewBrowserDevToolsCommand {
                @{ result = @{ value = '{"statusCode":200,"ok":true,"body":"fixture"}' } }
            }
            $null = Connect-PurviewPortal -ProfilePath $script:ssoRoot -SkipValidation
            $response = Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/'
            $response.StatusCode | Should -Be 200
            $script:blockedAtCleanup | Should -Be 2
            (Open-PurviewSsoProfile -Path $script:ssoRoot).Dispose()
            [IO.File]::Delete((Join-Path $script:ssoRoot '.purview-sso'))
            { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/' } | Should -Throw '*unavailable*'
            Should -Invoke Start-PurviewBrowserProcess -Exactly -Times 2
        }

        It 'reports profile preparation timeout and releases the lease without launching' {
            Mock Get-PurviewUnusedTcpPort { $script:ssoTime = 30001L; 9222 }
            $options = $script:ssoOptions
            $failure = { Connect-PurviewPortal @options -TimeoutSeconds 30 } | Should -Throw '*timed out at ProfilePreparation*' -PassThru
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewBrowserSignInTimedOut*'
            $failure.TargetObject.ElapsedMilliseconds | Should -Be 30001
            Should -Invoke Start-PurviewBrowserProcess -Exactly -Times 0
            (Open-PurviewSsoProfile -Path $script:ssoRoot).Dispose()
        }

        It 'rejects invalid routes and conflicting inputs before discovery' {
            { Connect-PurviewPortal -SSO -Visible -TenantId 'bad&route' } | Should -Throw '*GUID*'
            { Connect-PurviewPortal -SSO -TenantId 'invalid' } | Should -Throw '*GUID*'
            { Connect-PurviewPortal -SSO -Visible -TenantId ([guid]::Empty) } | Should -Throw '*GUID*'
            { Connect-PurviewPortal -SSO:$false } | Should -Throw
            { Connect-PurviewPortal -SSO -Visible -TenantId $script:ssoTenant -SkipValidation } | Should -Throw
            { Connect-PurviewPortal -SSO -PrivateSession } | Should -Throw
            { Connect-PurviewPortal -SSO -Username 'fixture' } | Should -Throw
            { Connect-PurviewPortal -SSO -SccAuth 'fixture' } | Should -Throw
            Should -Invoke Resolve-PurviewBrowserPath -Times 0 -Exactly
        }
    }
}

Describe 'SSO resource tenant validation transport' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:wireFault = $null
            $script:registrationRotated = $false
            $null = Disconnect-PurviewPortal
            $script:targetTenant = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            $script:portalCalls = [Collections.Generic.List[object]]::new()
            Mock Invoke-PurviewBrowserAuthentication {
                @{
                    SccAuthCookieValue = 'candidate'
                    Cookies = @(
                        @{ name = 'sccauth'; value = 'candidate'; domain = 'purview.microsoft.com'; path = '/' }
                        @{ name = 'XSRF-TOKEN'; value = 'fixture'; domain = 'purview.microsoft.com'; path = '/' }
                    )
                }
            }
            Mock Invoke-WebRequest {
                $script:portalCalls.Add(@{
                    Uri = [string]$Uri
                    Session = $WebSession
                    RequestAgent = $WebSession.UserAgent
                    Route = $Headers.tenantid
                    Xtid = $Headers.'x-tid'
                    Active = $script:purviewPortalSession
                })
                $content = if ($Uri -like '*/api/Auth/getToken*') { '{"Token":"fixture-opaque"}' } else { '{}' }
                $status = 200
                switch ($script:wireFault) {
                    'CachedRoles 403' { if ($Uri -like '*/GetCachedRoles*') { $status = 403 } }
                    'SpaAuthCode 403' { if ($Uri -like '*/getSpaAuthCode') { $status = 403 } }
                    'broker 403' { if ($Uri -like '*/getToken*') { $status = 403 } }
                    'singleton broker array' { if ($Uri -like '*/getToken*') { $content = "[$content]" } }
                }
                @{ StatusCode = $status; Content = $content; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            Mock Invoke-RestMethod {
                $script:graphCall = @{
                    Uri = [string]$Uri
                    IsCandidateToken = [Net.NetworkCredential]::new('', $Token).Password -ceq 'fixture-opaque'
                    NoPortalState = -not $WebSession -and -not $Headers
                    Active = $script:purviewPortalSession
                    PortalCount = $script:portalCalls.Count
                }
                @{ value = @(@{ id = $script:targetTenant.ToUpperInvariant() }) }
            }
            $prior = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($key in 'sccauth','XSRF-TOKEN') { $prior.Cookies.Add([Net.Cookie]::new($key,'prior','/','purview.microsoft.com')) }
            $null = Connect-PurviewPortal -WebSession $prior -TenantId 'old' -SkipValidation
            $script:priorSession = $script:purviewPortalSession
            $script:priorConnection = $script:purviewPortalConnection
            $script:priorCache = $script:purviewAccessTokenCache
        }

        AfterEach { $null = Disconnect-PurviewPortal }

        It 'uses the expected SSO user agent for <Case>' -ForEach @(
            @{ Case = 'wrapper'; Wrapper = $true; Agent = 'ExampleClient/1.0' }
            @{ Case = 'selector'; Wrapper = $false; Agent = 'ExampleClient/2.0' }
            @{ Case = 'blank'; Wrapper = $true; Agent = '   ' }
            @{ Case = 'omitted'; Wrapper = $false; Agent = $null }
        ) {
            $options = @{ TenantId = $script:targetTenant }
            if ($null -ne $Agent) { $options.UserAgent = $Agent }
            if ($Wrapper) { $null = Connect-PurviewPortalBySSO @options }
            else { $null = Connect-PurviewPortal -SSO @options }

            $custom = -not [string]::IsNullOrWhiteSpace($Agent)
            $expected = if ($custom) { $Agent } else { Get-PurviewDefaultUserAgent }
            Should -Invoke Invoke-PurviewBrowserAuthentication -Times 1 -Exactly -ParameterFilter {
                if ($custom) { $UserAgent -ceq $Agent } else { -not $UserAgent }
            }
            $script:portalCalls.Count | Should -Be 3
            foreach ($request in $script:portalCalls) {
                $request.RequestAgent | Should -BeExactly $expected
            }
            $script:purviewPortalSession.UserAgent | Should -BeExactly $expected
        }

        It 'routes all three portal requests on the candidate and makes one independent organization request' {
            $result = Connect-PurviewPortal -SSO -Visible -TenantId $script:targetTenant
            $result.TenantId | Should -BeExactly $script:targetTenant
            $script:portalCalls.Uri | Should -Be @(
                'https://purview.microsoft.com/api/v2/auth/GetCachedRoles?refreshCache=false'
                'https://purview.microsoft.com/api/Auth/getSpaAuthCode'
                'https://purview.microsoft.com/api/Auth/getToken?resource=https%3A%2F%2Fgraph.microsoft.com%2F'
            )
            foreach ($request in $script:portalCalls) {
                $request.Route | Should -Be $script:targetTenant
                $request.Xtid | Should -Be $script:targetTenant
                [object]::ReferenceEquals($request.Session, $script:purviewPortalSession) | Should -BeTrue
                [object]::ReferenceEquals($request.Active, $script:priorSession) | Should -BeTrue
            }
            Should -Invoke Invoke-RestMethod -Exactly -Times 1
            $script:graphCall.Uri | Should -BeExactly 'https://graph.microsoft.com/v1.0/organization?$select=id'
            $script:graphCall.IsCandidateToken | Should -BeTrue
            $script:graphCall.NoPortalState | Should -BeTrue
            $script:graphCall.PortalCount | Should -Be 3
            [object]::ReferenceEquals($script:graphCall.Active, $script:priorSession) | Should -BeTrue
            (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Verified'
        }

        It 'rejects <Shape> from the broker before Graph and isolates parser errors' -ForEach @(
            @{ Shape = 'trailing comma'; Json = '{"Token":"private-json-canary",}' }
            @{ Shape = 'comment'; Json = '{"Token":/*fixture*/"private-json-canary"}' }
            @{ Shape = 'duplicate'; Json = '{"Token":"first","Token":"private-json-canary"}' }
            @{ Shape = 'case variant'; Json = '{"Token":"first","token":"private-json-canary"}' }
            @{ Shape = 'escaped duplicate'; Json = '{"Token":"first","\u0054oken":"private-json-canary"}' }
            @{ Shape = 'excessive depth'; Json = '{"Token":"private-json-canary","extra":' + ('[' * 51) + '0' + (']' * 51) + '}' }
            @{ Shape = 'nested duplicate'; Json = '{"Token":"private-json-canary","extra":[{"key":1,"KEY":2}]}' }
        ) {
            $script:brokerJson = $Json
            Mock Invoke-WebRequest -ParameterFilter { $Uri -like '*/api/Auth/getToken*' } {
                @{ StatusCode = 200; Content = $script:brokerJson; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            $ev = @()
            $failure = $null
            try { $null = Connect-PurviewPortal -SSO -Visible -TenantId $script:targetTenant -ErrorVariable +ev -ErrorAction Stop }
            catch { $failure = $_ }
            $failure.Exception.Message | Should -BeExactly 'Purview connection validation failed at ResourceTenant. Reconnect and try again.'
            (@($ev) + @($global:Error) -join ' ') | Should -Not -Match 'private-json-canary|JsonReaderException|Ambiguous JSON property names'
            Should -Invoke Invoke-WebRequest -Exactly -Times 3
            Should -Invoke Invoke-RestMethod -Exactly -Times 0
            [object]::ReferenceEquals($script:priorSession, $script:purviewPortalSession) | Should -BeTrue
        }

        It 'accepts an unambiguous object with repeated keys in separate nested objects' {
            Mock Invoke-WebRequest -ParameterFilter { $Uri -like '*/api/Auth/getToken*' } {
                @{ StatusCode = 200; Content = '{"token":"fixture-opaque","extra":[{"id":1},{"id":2}]}'; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            $null = Connect-PurviewPortal -SSO -Visible -TenantId $script:targetTenant
            $script:graphCall.IsCandidateToken | Should -BeTrue
            Should -Invoke Invoke-RestMethod -Exactly -Times 1
            (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Verified'
        }

        It 'preserves permissive ordinary portal response parsing outside the opt-in path' {
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Content = '{"item":"first","item":"last",}'; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            $ordinary = Invoke-PurviewPortalRequest -Path '/api/fixture' -SkipConnectionRefresh
            $ordinary.item | Should -BeExactly 'last'
            Should -Invoke Invoke-RestMethod -Exactly -Times 0
        }

        It 'refuses <Fault> on the actual portal request path before publishing' -ForEach @(
            @{ Fault = 'CachedRoles 403'; Stage = 'CachedRoles'; Calls = 1 }
            @{ Fault = 'SpaAuthCode 403'; Stage = 'SpaAuthCode'; Calls = 2 }
            @{ Fault = 'broker 403'; Stage = 'ResourceTenant'; Calls = 3 }
            @{ Fault = 'singleton broker array'; Stage = 'ResourceTenant'; Calls = 3 }
            @{ Fault = 'registration cookie rotation'; Stage = 'ResourceTenant'; Calls = 3; GraphCalls = 1 }
        ) {
            $script:wireFault = $Fault
            if ($Fault -eq 'registration cookie rotation') {
                $script:registrar = (Get-Command Register-PurviewActiveSessionHeader).ScriptBlock
                Mock Register-PurviewActiveSessionHeader { & $script:registrar }
                Mock Register-PurviewActiveSessionHeader -ParameterFilter {
                    $Active -and $script:portalCalls.Count -eq 3 -and
                    [object]::ReferenceEquals($Active, $script:portalCalls[2].Session)
                } {
                    & $script:registrar -Active $Active
                    $Active.Cookies.Add([Net.Cookie]::new('sccauth', 'rotated', '/', 'purview.microsoft.com'))
                    $script:registrationRotated = $true
                }
            }
            $failure = { Connect-PurviewPortal -SSO -Visible -TenantId $script:targetTenant } | Should -Throw -PassThru
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewConnectionValidationFailed*'
            $failure.Exception.Message | Should -BeExactly "Purview connection validation failed at $Stage. Reconnect and try again."
            $script:portalCalls.Count | Should -Be $Calls
            Should -Invoke Invoke-RestMethod -Exactly -Times ([int]$GraphCalls)
            if ($GraphCalls) { $script:registrationRotated | Should -BeTrue }
            [object]::ReferenceEquals($script:priorSession, $script:purviewPortalSession) | Should -BeTrue
            [object]::ReferenceEquals($script:priorConnection, $script:purviewPortalConnection) | Should -BeTrue
            [object]::ReferenceEquals($script:priorCache, $script:purviewAccessTokenCache) | Should -BeTrue
        }

        It 'refuses a non-portal result before any request' {
            Mock Invoke-PurviewBrowserAuthentication { @{ EstsAuthCookieValue = 'fixture' } }
            { Connect-PurviewPortal -SSO -Visible -TenantId $script:targetTenant } | Should -Throw '*portal sign-in*'
            $script:portalCalls.Count | Should -Be 0
            [object]::ReferenceEquals($script:priorSession, $script:purviewPortalSession) | Should -BeTrue
        }
    }
}
