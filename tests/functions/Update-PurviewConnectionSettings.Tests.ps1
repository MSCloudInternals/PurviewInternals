[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Isolated runspace fixtures expose receipts across invocations.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stand-in commands accept the parameters supplied by the production caller.')]
param()

Describe 'Update-PurviewConnectionSettings' {
    It 'refreshes client package version from the Purview home page content' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                Username             = 'user@contoso.com'
                ClientVersion        = '1.0.1000.0'
                ClientPackageVersion = '1.1.100.0'
                RefreshedAt          = Get-Date
                SupportsProxyTenantInjection = $true
            }
            $script:purviewPortalHeaders = @{}

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Content = @'
<html>
<script src="/scc-runtime/1.1.999.1/runtime.js"></script>
<script>window.__boot = {"client-version":"1.0.9999.1"};</script>
</html>
'@
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $result = Update-PurviewConnectionSettings

            $result.ClientVersion | Should -Be '1.0.9999.1'
            $result.ClientPackageVersion | Should -Be '1.1.999.1'
            $result.ClientVersion = 'fixture-caller-edit'
            (Get-PurviewConnection).ClientVersion | Should -Be '1.0.9999.1'
            $script:purviewPortalHeaders['client-version'] | Should -Be '1.0.9999.1'
        }
    }
}

Describe 'Purview refresh diagnostics' {
    It 'keeps refresh transport details out of emitted diagnostics with debug <DebugEnabled>' -TestCases @(
        @{ DebugEnabled = $false }
        @{ DebugEnabled = $true }
    ) {
        param($DebugEnabled)

        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest, $EnableDebug)

                $module = Import-Module $ModuleManifest -PassThru
                & $module {
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:purviewPortalSession.Headers['Authorization'] = 'synthetic-refresh-auth-canary'
                    function script:Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'synthetic-cookie' } }
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, $MaximumRedirection, $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                        Write-Debug $WebSession.Headers['Authorization']
                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            throw [TimeoutException]::new('synthetic-refresh-home-canary')
                        }
                        throw 'Unexpected fixture request.'
                    }
                }
                try { Update-PurviewConnectionSettings -Debug:$EnableDebug }
                catch { $_ }
            }).AddArgument($manifest).AddArgument($DebugEnabled)

            $record = @($runner.Invoke())
            $record | Should -HaveCount 1
            $record[0].FullyQualifiedErrorId | Should -BeLike 'PurviewConnectionRefreshFailed*'
            $record[0].Exception.Message | Should -Match 'Reconnect with Connect-PurviewPortal'
            ($record[0].Exception.Message + ($runner.Streams.Debug.Message -join ' ')) | Should -Not -Match 'synthetic-refresh-'
        }
        finally {
            $runner.Dispose()
        }
    }

    It 'reports a fixed verbose message when optional metadata fails and still refreshes the connection' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest)

                $module = Import-Module $ModuleManifest -PassThru
                & $module {
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:purviewPortalHeaders = @{}
                    $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
                    $script:refreshRequests = [System.Collections.Generic.List[object]]::new()
                    $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic-cookie', '/', 'purview.microsoft.com'))
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, $MaximumRedirection, $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                        $script:refreshRequests.Add([pscustomobject]@{
                            Path = ([uri]$Uri).AbsolutePath
                            ConnectionTimeoutSeconds = $ConnectionTimeoutSeconds
                            OperationTimeoutSeconds = $OperationTimeoutSeconds
                        })
                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            return [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9988.1"}' }
                        }
                        if ($Uri -like 'https://purview.microsoft.com/api/Auth/getToken?*') {
                            if (-not $SkipHttpErrorCheck) { throw 'Expected the portal broker to inspect HTTP status.' }
                            Write-Debug 'synthetic-refresh-broker-debug-canary'
                            Write-Verbose 'synthetic-refresh-broker-verbose-canary'
                            throw [TimeoutException]::new('synthetic-refresh-broker-error-canary')
                        }
                        throw 'Unexpected fixture request.'
                    }
                }
                Update-PurviewConnectionSettings -Debug -Verbose
                & $module { $script:refreshRequests.ToArray() }
            }).AddArgument($manifest)

            $result = @($runner.Invoke())
            $result | Should -HaveCount 3
            $result[0].ClientVersion | Should -BeExactly '1.0.9988.1'
            $requests = $result[1..2]
            ($requests.Path -join ',') | Should -BeExactly '/,/api/Auth/getToken'
            foreach ($request in $requests) {
                $request.ConnectionTimeoutSeconds | Should -Be 20
                $request.OperationTimeoutSeconds | Should -Be 20
            }
            $runner.Streams.Error | Should -HaveCount 0
            $verbose = $runner.Streams.Verbose.Message -join ' '
            $verbose | Should -Match 'The optional Purview connection metadata refresh failed'
            ($verbose + ($runner.Streams.Debug.Message -join ' ')) | Should -Not -Match 'synthetic-refresh-'
        }
        finally {
            $runner.Dispose()
        }
    }
}

Describe 'Purview refresh during reconnect' {
    It 'discards the previous connection after replacement during <Stage> (transport fails: <TransportFails>, reusing session: <ReuseSession>)' -TestCases @(
        @{ Stage = 'Home'; TransportFails = $false; ReuseSession = $false }
        @{ Stage = 'Home'; TransportFails = $true; ReuseSession = $false }
        @{ Stage = 'OptionalMetadata'; TransportFails = $false; ReuseSession = $false }
        @{ Stage = 'OptionalMetadata'; TransportFails = $true; ReuseSession = $false }
        @{ Stage = 'Home'; TransportFails = $false; ReuseSession = $true }
    ) {
        param($Stage, $TransportFails, $ReuseSession)

        InModuleScope PurviewInternals -Parameters @{ Stage = $Stage; TransportFails = $TransportFails; ReuseSession = $ReuseSession } {
            param($Stage, $TransportFails, $ReuseSession)

            $null = Disconnect-PurviewPortal
            $first = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($session in @($first, $replacement)) {
                $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
                $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            }
            try {
                $null = Connect-PurviewPortal -WebSession $first -TenantId 'fixture-tenant-a' -ClientVersion '1.0.1111.0' -SkipValidation
                $originalSession = $script:purviewPortalSession
                $originalRevision = $script:purviewConnectionRevision
                $originalEpoch = $script:purviewDisconnectEpoch
                $replaceConnection = {
                    $candidate = if ($ReuseSession) { $first } else { $replacement }
                    $null = Connect-PurviewPortal -WebSession $candidate -TenantId 'fixture-tenant-b' -ClientVersion '1.0.2222.0' -SkipValidation
                    $script:replacementConnection = $script:purviewPortalConnection
                    $script:replacementRefreshTime = $script:replacementConnection.RefreshedAt
                    if ($TransportFails) {
                        throw [TimeoutException]::new('Synthetic previous-connection transport failure.')
                    }
                }

                Mock Invoke-WebRequest {
                    if ($Stage -eq 'Home') { & $replaceConnection }
                    [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9999.1"}' }
                } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
                Mock Invoke-PurviewPortalRequest { & $replaceConnection }

                $failure = $null
                $result = $null
                try { $result = Update-PurviewConnectionSettings -ErrorAction Stop }
                catch { $failure = $_ }

                [object]::ReferenceEquals($script:purviewDisconnectEpoch, $originalEpoch) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewConnectionRevision, $originalRevision) | Should -BeFalse
                [object]::ReferenceEquals($script:purviewPortalSession, $originalSession) | Should -Be $ReuseSession
                $connection = Get-PurviewConnection
                [object]::ReferenceEquals($script:purviewPortalConnection, $script:replacementConnection) | Should -BeTrue
                $connection.ClientVersion | Should -BeExactly '1.0.2222.0'
                $connection.TenantId | Should -BeExactly 'fixture-tenant-b'
                $connection.RefreshedAt | Should -Be $script:replacementRefreshTime
                $script:purviewPortalHeaders['client-version'] | Should -BeExactly '1.0.2222.0'
                $script:purviewPortalHeaders['tenantid'] | Should -BeExactly 'fixture-tenant-b'

                $result | Should -BeNullOrEmpty
                $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewPortalConnectionChanged*'
                $failure.Exception.Message | Should -Not -Match 'Synthetic previous-connection'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
                if ($Stage -eq 'Home') {
                    Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
                }
                else {
                    Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 1 -ParameterFilter {
                        [object]::ReferenceEquals($WebSession, $originalSession)
                    }
                }
            }
            finally {
                $null = Disconnect-PurviewPortal
                Remove-Variable replacementConnection, replacementRefreshTime -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }

    It 'stops an implicit refresh before the original public read can dispatch under ErrorAction Ignore' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest)

                $global:module = Import-Module $ModuleManifest -PassThru
                & $global:module {
                    $script:fixtureReadPaths = [System.Collections.Generic.List[string]]::new()
                    $first = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:fixtureReplacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    foreach ($session in @($first, $script:fixtureReplacement)) {
                        $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
                        $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
                    }
                    $null = Connect-PurviewPortal -WebSession $first -SkipValidation
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, $MaximumRedirection, $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                        $script:fixtureReadPaths.Add([string]$Uri)
                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            $null = Connect-PurviewPortal -WebSession $script:fixtureReplacement -TenantId 'fixture-tenant-b' -ClientVersion '1.0.2222.0' -SkipValidation
                            return [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9999.1"}' }
                        }
                        throw 'An unexpected fixture request was attempted.'
                    }
                }

                Get-PurviewCachedRole -ErrorAction Ignore
            }).AddArgument($manifest)

            $fixtureOutput = @()
            $fixtureFailureId = $null
            try { $fixtureOutput = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $fixtureFailureId = $_.Exception.InnerException.ErrorRecord.FullyQualifiedErrorId
            }
            $fixtureFailureId | Should -BeLike 'PurviewPortalConnectionChanged*'
            $fixtureOutput | Should -BeNullOrEmpty

            $runner.Commands.Clear()
            $null = $runner.AddScript({
                & $global:module { $script:fixtureReadPaths.ToArray() }
                (Get-PurviewConnection).ClientVersion
            })
            @($runner.Invoke()) | Should -Be @('https://purview.microsoft.com/', '1.0.2222.0')
        }
        finally {
            $runner.Dispose()
        }
    }
}

Describe 'Refresh request connection binding' {
    It 'handles <Boundary> through <Surface> with ErrorAction <Action>' -ForEach @(
        @{ Boundary = 'Predicate'; Surface = 'Portal'; Action = 'Ignore'; NeedsRefresh = $true; ExpectedSends = @() }
        @{ Boundary = 'Predicate'; Surface = 'Proxy'; Action = 'SilentlyContinue'; NeedsRefresh = $false; ExpectedSends = @() }
        @{ Boundary = 'Predicate'; Surface = 'Page'; Action = 'Ignore'; NeedsRefresh = $true; ExpectedSends = @() }
        @{ Boundary = 'Predicate'; Surface = 'Header'; Action = 'Ignore'; NeedsRefresh = $false; ExpectedSends = @() }
        @{ Boundary = 'BrokerPreparation'; Surface = 'Refresh'; Action = 'Ignore'; ExpectedSends = @('home') }
        @{ Boundary = 'BrokerResponse'; Surface = 'Refresh'; Action = 'SilentlyContinue'; ExpectedSends = @('home', 'broker') }
        @{ Boundary = 'BrokerFailure'; Surface = 'Refresh'; Action = 'Ignore'; ExpectedSends = @('home', 'broker') }
        @{ Boundary = 'Independent'; Surface = 'Portal'; Action = 'Stop'; ExpectedSends = @('independent') }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest, $FixtureBoundary, $FixtureNeedsRefresh)

                $global:purviewBindingFixture = Import-Module $ModuleManifest -PassThru
                & $global:purviewBindingFixture {
                    param($FixtureBoundary, $FixtureNeedsRefresh)

                    $script:boundary = $FixtureBoundary
                    $script:needsRefresh = $FixtureNeedsRefresh
                    $script:wireCalls = [System.Collections.Generic.List[string]]::new()
                    $script:predicateCalls = 0
                    $script:brokerReads = 0
                    $first = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:fixtureReplacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:fixtureIndependent = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    foreach ($session in @($first, $script:fixtureReplacement, $script:fixtureIndependent)) {
                        $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
                        $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
                    }
                    $null = Connect-PurviewPortal -WebSession $first -TenantId 'fixture-original' -SkipValidation

                    function script:Set-PurviewBindingFixtureReplacement {
                        $null = Connect-PurviewPortal -WebSession $script:fixtureReplacement -TenantId 'fixture-replacement' -ClientVersion '1.0.2222.0' -SkipValidation
                    }
                    function script:Test-PurviewConnectionRefreshRequired {
                        param($WebSession, [switch]$RequireXsrfCookie)
                        $script:predicateCalls++
                        if ($script:boundary -eq 'Predicate') { Set-PurviewBindingFixtureReplacement }
                        return [bool]$script:needsRefresh
                    }
                    function script:Get-PurviewPortalContextHeaders {
                        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The stand-in must match the production command name.')]
                        param($Mode, $TenantId)
                        if ($script:boundary -in @('BrokerPreparation', 'Independent')) {
                            Set-PurviewBindingFixtureReplacement
                        }
                        @{}
                    }
                    function script:Get-PurviewJwtTokenDetail {
                        param($AccessToken)
                        $script:brokerReads++
                        throw 'Unexpected fixture metadata decoding.'
                    }
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, $MaximumRedirection, $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            $script:wireCalls.Add('home')
                            return [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9999.1"}' }
                        }
                        if ($Uri -like 'https://purview.microsoft.com/api/Auth/getToken?*') {
                            if (-not $SkipHttpErrorCheck) { throw 'Expected the portal broker to inspect HTTP status.' }
                            $script:wireCalls.Add('broker')
                            if ($script:boundary -in @('BrokerResponse', 'BrokerFailure')) {
                                Set-PurviewBindingFixtureReplacement
                            }
                            if ($script:boundary -eq 'BrokerFailure') { throw 'Fixture broker failure.' }
                            return [pscustomobject]@{ Content = '{"Token":"synthetic-metadata"}'; Headers = @{ 'Content-Type' = 'application/json' } }
                        }
                        if ([object]::ReferenceEquals($WebSession, $script:fixtureIndependent)) {
                            $script:wireCalls.Add('independent')
                            return [pscustomobject]@{ Content = '{"ok":true}'; Headers = @{ 'Content-Type' = 'application/json' } }
                        }
                        $script:wireCalls.Add('original')
                        throw 'Unexpected original request dispatch.'
                    }
                } $FixtureBoundary $FixtureNeedsRefresh
            }).AddArgument($manifest).AddArgument($Boundary).AddArgument([bool]$NeedsRefresh)
            $null = $runner.Invoke()
            $runner.Streams.Error | Should -HaveCount 0

            $runner.Commands.Clear()
            $null = $runner.AddScript({
                param($FixtureSurface, $FixtureBoundary, $FixtureAction)
                & $global:purviewBindingFixture {
                    param($FixtureSurface, $FixtureBoundary, $FixtureAction)
                    switch ($FixtureSurface) {
                        'Portal' {
                            $arguments = @{ Path = '/fixture'; ErrorAction = $FixtureAction }
                            if ($FixtureBoundary -eq 'Independent') { $arguments.WebSession = $script:fixtureIndependent }
                            Invoke-PurviewPortalRequest @arguments
                        }
                        'Proxy' { Invoke-PurviewProxyRequest -Path '/fixture' -ErrorAction $FixtureAction }
                        'Page' { Invoke-PurviewPageRequest -Path '/fixture' -ErrorAction $FixtureAction }
                        'Header' { Get-PurviewPortalRequestHeader -ErrorAction $FixtureAction }
                        'Refresh' { Update-PurviewConnectionSettings -ErrorAction $FixtureAction }
                    }
                } $FixtureSurface $FixtureBoundary $FixtureAction
            }).AddArgument($Surface).AddArgument($Boundary).AddArgument($Action)

            $fixtureOutput = @()
            $fixtureFailure = $null
            try { $fixtureOutput = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $fixtureFailure = $_.Exception.InnerException.ErrorRecord
            }

            $runner.Commands.Clear()
            $null = $runner.AddScript({
                & $global:purviewBindingFixture {
                    [pscustomobject]@{
                        WireCalls = $script:wireCalls.ToArray()
                        PredicateCalls = $script:predicateCalls
                        BrokerReads = $script:brokerReads
                        ClientVersion = $script:purviewPortalConnection.ClientVersion
                    }
                }
            })
            $receipt = @($runner.Invoke())[0]
            ($receipt.WireCalls -join ',') | Should -BeExactly ($ExpectedSends -join ',')
            $receipt.PredicateCalls | Should -Be ([int]($Boundary -eq 'Predicate'))
            $receipt.BrokerReads | Should -Be 0
            $receipt.ClientVersion | Should -BeExactly '1.0.2222.0'

            if ($Boundary -eq 'Independent') {
                $fixtureFailure | Should -BeNullOrEmpty
                $fixtureOutput[0].ok | Should -BeTrue
            }
            else {
                $fixtureFailure.FullyQualifiedErrorId | Should -BeLike 'PurviewPortalConnectionChanged*'
                $fixtureOutput | Should -BeNullOrEmpty
            }
        }
        finally { $runner.Dispose() }
    }
}

Describe 'Implicit Purview tenant discovery retry' {
    It 'backs off across portal and proxy reads after <DiscoveryOutcome>' -TestCases @(
        @{ DiscoveryOutcome = 'an empty response' }
        @{ DiscoveryOutcome = 'a transport failure' }
    ) {
        param($DiscoveryOutcome)

        InModuleScope PurviewInternals -Parameters @{ DiscoveryOutcome = $DiscoveryOutcome } {
            param($DiscoveryOutcome)

            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-auth', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', 'purview.microsoft.com'))
            $script:retryTestNow = [datetime]::new(2026, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)
            $script:retryTestFailHome = $false
            Mock Get-Date { $script:retryTestNow }
            Mock Invoke-WebRequest { throw 'Unexpected fixture request.' }
            Mock Invoke-WebRequest {
                if ($script:retryTestFailHome) {
                    throw [TimeoutException]::new('Synthetic home refresh timeout.')
                }
                [pscustomobject]@{ StatusCode = 200; Content = '{"client-version":"1.0.9999.1"}' }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
            Mock Invoke-WebRequest {
                if ($DiscoveryOutcome -eq 'a transport failure') {
                    throw [TimeoutException]::new('Synthetic discovery timeout.')
                }
                [pscustomobject]@{ Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri -like 'https://purview.microsoft.com/api/Auth/getToken?*' }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Content = '{"cachedRoles":{"fixtureRole":true}}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri -like 'https://purview.microsoft.com/api/v2/auth/GetCachedRoles?*' }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Content = '{"OsPlatforms":["fixture-platform"]}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri -like 'https://purview.microsoft.com/apiproxy/*' }

            try {
                $null = Connect-PurviewPortal -WebSession $session -SkipValidation
                $connection = $script:purviewPortalConnection
                (Get-PurviewCachedRole).cachedRoles.fixtureRole | Should -BeTrue
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }

                $script:retryTestNow = $script:retryTestNow.AddSeconds(299)
                (Get-PurviewDeviceFilter).OsPlatforms | Should -Be 'fixture-platform'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
                $connection.TenantId | Should -BeNullOrEmpty
                $connection.SupportsProxyTenantInjection | Should -BeFalse
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    $Uri -like '*/apiproxy/*' -and $Uri -notlike '*tenantid=*' -and
                        -not $Headers.ContainsKey('tenantid') -and -not $Headers.ContainsKey('x-tid')
                }

                $script:retryTestNow = $script:retryTestNow.AddSeconds(1)
                $previousRefresh = $connection.RefreshedAt
                $script:retryTestFailHome = $true
                { Get-PurviewCachedRole -ErrorAction Stop } | Should -Throw -ErrorId 'PurviewConnectionRefreshFailed*'
                $connection.RefreshedAt | Should -Be $previousRefresh
                $script:retryTestFailHome = $false
                $null = Get-PurviewCachedRole
                Should -Invoke Invoke-WebRequest -Exactly -Times 2 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }

                $null = Update-PurviewConnectionSettings
                Should -Invoke Invoke-WebRequest -Exactly -Times 3 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }

                $connection.ClientPackageVersion = $null
                $null = Get-PurviewCachedRole
                $connection.ClientPackageVersion | Should -Not -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Exactly -Times 4 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }

                $null = Connect-PurviewPortal -WebSession $session -SkipValidation
                [object]::ReferenceEquals($script:purviewPortalSession, $session) | Should -BeTrue
                $null = Get-PurviewCachedRole
                Should -Invoke Invoke-WebRequest -Exactly -Times 5 -ParameterFilter { $Uri -like '*/api/Auth/getToken?*' }
            }
            finally {
                $null = Disconnect-PurviewPortal
                Remove-Variable retryTestNow, retryTestFailHome -Scope Script
            }
        }
    }

    It 'refreshes only the affected path after <Change>' -TestCases @(
        @{ Change = 'XSRF expiry' }
        @{ Change = 'sign-in replacement before a proxy read' }
        @{ Change = 'sign-in replacement before a portal read' }
        @{ Change = 'sign-in replacement during discovery' }
        @{ Change = 'parent-domain conflict before retry check' }
        @{ Change = 'parent-domain conflict when recording' }
        @{ Change = 'soft-hyphen conflict before retry check' }
        @{ Change = 'soft-hyphen conflict when recording' }
        @{ Change = 'broker path conflict when recording' }
        @{ Change = 'proxy path conflict before retry check' }
        @{ Change = 'matching parent-domain and path cookies' }
    ) {
        param($Change)

        InModuleScope PurviewInternals -Parameters @{ Change = $Change } {
            param($Change)

            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-sign-in-a', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf-a', '/', 'purview.microsoft.com'))
            $now = [datetime]::new(2026, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)
            Mock Get-Date { $now }
            Mock Invoke-WebRequest { throw 'Unexpected fixture request.' }
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf-renewed', '/', 'purview.microsoft.com'))
                [pscustomobject]@{ StatusCode = 200; Content = '{}' }
            } -ParameterFilter { $Uri.AbsolutePath -eq '/' }
            Mock Invoke-WebRequest {
                if ($Change -eq 'sign-in replacement during discovery') {
                    $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-sign-in-b', '/', 'purview.microsoft.com'))
                }
                [pscustomobject]@{ Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri.AbsolutePath -eq '/api/Auth/getToken' }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Content = '{"cachedRoles":{"fixtureRole":true}}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri.AbsolutePath -eq '/api/v2/auth/GetCachedRoles' }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Content = '{"OsPlatforms":["fixture-platform"]}'; Headers = @{ 'Content-Type' = 'application/json' } }
            } -ParameterFilter { $Uri.AbsolutePath -like '/apiproxy/*' }

            try {
                $connection = Connect-PurviewPortal -WebSession $session -SkipValidation
                $revision = $script:purviewConnectionRevision
                $extraCookie = switch -Wildcard ($Change) {
                    'parent-domain conflict*' { [System.Net.Cookie]::new('sccauth', 'fixture-conflict', '/', '.microsoft.com') }
                    'soft-hyphen conflict*' { [System.Net.Cookie]::new('sccauth', "fixture-sign-in-`u{00AD}a", '/', '.microsoft.com') }
                    'broker path conflict*' { [System.Net.Cookie]::new('sccauth', 'fixture-conflict', '/api/Auth', 'purview.microsoft.com') }
                    'proxy path conflict*' { [System.Net.Cookie]::new('sccauth', 'fixture-conflict', '/apiproxy/cpm', 'purview.microsoft.com') }
                }
                if ($Change -like '*when recording') {
                    $session.Cookies.Add($extraCookie)
                }
                (Get-PurviewCachedRole).cachedRoles.fixtureRole | Should -BeTrue
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri.AbsolutePath -eq '/api/Auth/getToken' }

                if ($Change -like '*when recording') {
                    $extraCookie.Expired = $true
                    $session.Cookies.Add($extraCookie)
                }
                elseif ($Change -like '*before retry check') {
                    $session.Cookies.Add($extraCookie)
                }
                elseif ($Change -eq 'matching parent-domain and path cookies') {
                    $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-sign-in-a', '/', '.microsoft.com'))
                    $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-sign-in-a', '/api/Auth', 'purview.microsoft.com'))
                    $null = Update-PurviewConnectionSettings
                }

                if ($Change -eq 'XSRF expiry') {
                    $session.Cookies.GetCookies([uri]'https://purview.microsoft.com/')['XSRF-TOKEN'].Expired = $true
                    (Get-PurviewCachedRole).cachedRoles.fixtureRole | Should -BeTrue
                    Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $Uri.AbsolutePath -eq '/' }
                }
                elseif ($Change -like 'sign-in replacement before*') {
                    $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-sign-in-b', '/', 'purview.microsoft.com'))
                }

                if ($Change -eq 'sign-in replacement before a portal read') {
                    (Get-PurviewCachedRole).cachedRoles.fixtureRole | Should -BeTrue
                    Should -Invoke Invoke-WebRequest -Exactly -Times 2 -ParameterFilter { $Uri.AbsolutePath -eq '/api/Auth/getToken' }
                }

                (Get-PurviewDeviceFilter -ErrorAction Stop).OsPlatforms | Should -Be 'fixture-platform'
                (Get-PurviewCachedRole).cachedRoles.fixtureRole | Should -BeTrue
                # With a persistent conflict, even the proxy header and dispatch checks retry independently.
                $expectedRefreshes = if ($Change -like '*before retry check') { 4 } else { 2 }
                Should -Invoke Invoke-WebRequest -Exactly -Times $expectedRefreshes -ParameterFilter { $Uri.AbsolutePath -eq '/' }
                Should -Invoke Invoke-WebRequest -Exactly -Times $expectedRefreshes -ParameterFilter { $Uri.AbsolutePath -eq '/api/Auth/getToken' }
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    $Uri.AbsolutePath -like '/apiproxy/*' -and $Headers['x-xsrf-token'] -eq 'fixture-xsrf-renewed' -and
                        -not $Headers.ContainsKey('tenantid') -and -not $Headers.ContainsKey('x-tid')
                }
                [object]::ReferenceEquals($script:purviewPortalSession, $session) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewConnectionRevision, $revision) | Should -BeTrue
                $connection.TenantId | Should -BeNullOrEmpty
                $connection.SupportsProxyTenantInjection | Should -BeFalse
            }
            finally {
                $null = Disconnect-PurviewPortal
            }
        }
    }

}
