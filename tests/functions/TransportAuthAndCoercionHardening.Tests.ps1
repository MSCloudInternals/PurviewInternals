Describe 'Purview refresh failure handling' {
    It 'rejects HTTP <Status> with a <CookieHost> XSRF cookie and keeps the prior connection' -ForEach @(
        @{ Status = 301; CookieHost = 'purview.microsoft.com' }
        @{ Status = 302; CookieHost = 'purview.microsoft.com' }
        @{ Status = 401; CookieHost = 'purview.microsoft.com' }
        @{ Status = 403; CookieHost = 'purview.microsoft.com' }
        @{ Status = 500; CookieHost = 'purview.microsoft.com' }
        @{ Status = 200; CookieHost = 'compliance.microsoft.com' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Status = $Status; CookieHost = $CookieHost } {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.MaximumRedirection = 5
            $session.MaximumRetryCount = 3
            $session.Headers['X-XSRF-Token'] = 'stale-header'
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'session-cookie', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-xsrf', '/', $CookieHost))

            $oldSession = $script:purviewPortalSession
            $oldConnection = $script:purviewPortalConnection
            $oldIdentity = $script:purviewConnectionIdentity
            $oldHeaders = $script:purviewPortalHeaders
            try {
                $script:purviewPortalSession = $session
                $identity = $script:purviewConnectionIdentity = [pscustomobject]@{ Username = 'existing-user' }
                $script:purviewPortalConnection = [pscustomobject]@{ ClientVersion = '1.0.0.0' }
                $script:purviewPortalHeaders = @{ 'client-version' = '1.0.0.0' }

                $requests = [System.Collections.Generic.List[object]]::new()
                Mock Invoke-WebRequest {
                    $requests.Add([pscustomobject]@{
                        Uri = $Uri.AbsoluteUri
                        Redirections = $MaximumRedirection
                        Retries = $MaximumRetryCount
                        SessionRedirections = $WebSession.MaximumRedirection
                        SessionRetries = $WebSession.MaximumRetryCount
                        HasXsrfHeader = 'x-xsrf-token' -in $WebSession.Headers.Keys -or 'x-xsrf-token' -in $Headers.Keys
                        SessionCookie = $WebSession.Cookies.GetCookies($Uri)['sccauth'].Value
                    })
                    [pscustomobject]@{
                        StatusCode = $Status
                        Headers = @{ Location = 'redirect-canary'; 'Set-Cookie' = 'cookie-canary' }
                        Content = '{"client-version":"2.0.0.0"}'
                    }
                }
                Mock Invoke-PurviewPortalRequest { throw 'Unexpected tenant discovery.' }

                { Update-PurviewConnectionSettings } |
                    Should -Throw 'Refreshing the Purview portal session failed. Reconnect with Connect-PurviewPortal.'
                $requests | Should -HaveCount 1
                $requests[0].Uri | Should -Be 'https://purview.microsoft.com/'
                $requests[0].Redirections | Should -Be 0
                $requests[0].Retries | Should -Be 0
                $requests[0].SessionRedirections | Should -Be 0
                $requests[0].SessionRetries | Should -Be 0
                $requests[0].HasXsrfHeader | Should -BeFalse
                $requests[0].SessionCookie | Should -Be 'session-cookie'
                Should -Invoke Invoke-PurviewPortalRequest -Exactly -Times 0
                [object]::ReferenceEquals($script:purviewConnectionIdentity, $identity) | Should -BeTrue
                $script:purviewPortalConnection.ClientVersion | Should -Be '1.0.0.0'
                $script:purviewPortalHeaders['client-version'] | Should -Be '1.0.0.0'
                $session.Headers['X-XSRF-Token'] | Should -Be 'stale-header'
                $session.MaximumRedirection | Should -Be 5
                $session.MaximumRetryCount | Should -Be 3
            }
            finally {
                $script:purviewPortalSession = $oldSession
                $script:purviewPortalConnection = $oldConnection
                $script:purviewConnectionIdentity = $oldIdentity
                $script:purviewPortalHeaders = $oldHeaders
                $session.Dispose()
            }
        }
    }
}

Describe 'Purview refresh cookie isolation over HTTP' {
    It 'publishes cookie updates only after a valid HTTP <Status> refresh' -ForEach @(
        @{ Status = '301 Moved Permanently' }
        @{ Status = '302 Found' }
        @{ Status = '403 Forbidden' }
        @{ Status = '500 Internal Server Error' }
        @{ Status = '200 OK'; Accepted = $true }
    ) {
        $exercise = {
            param($Manifest, [uri]$Endpoint)

            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            & $module {
                param($Endpoint)

                $ErrorActionPreference = 'Stop'
                $script:refreshTestEndpoint = $Endpoint
                $script:refreshTestReceivedCookie = $null
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $session.Cookies.SetCookies([uri]'https://purview.microsoft.com/', 'sccauth=fixture-auth; Path=/')
                    $session.Cookies.SetCookies([uri]'https://purview.microsoft.com/', 'XSRF-TOKEN=portal-original; Path=/')
                    $session.Cookies.SetCookies($Endpoint, 'XSRF-TOKEN=original; Path=/')
                    $session.Cookies.SetCookies($Endpoint, 'unrelated=kept; Path=/')
                    $session.Cookies.SetCookies($Endpoint, 'retired=old; Path=/')
                    $session.Cookies.SetCookies([uri]'https://purview.microsoft.us/', 'sovereign=kept; Path=/')
                    $jar = $session.Cookies
                    $script:purviewPortalSession = $session
                    $script:purviewPortalHeaders = @{}
                    $script:purviewPortalConnection = [pscustomobject]@{
                        ClientVersion = '1.0'
                        TenantId = 'fixture-tenant'
                        Username = 'fixture-user'
                        RefreshedAt = [datetime]::MinValue
                        SupportsProxyTenantInjection = $true
                    }

                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param(
                            $Uri, $Method, $WebSession, $Headers, $MaximumRedirection, $MaximumRetryCount,
                            $ConnectionTimeoutSeconds, $OperationTimeoutSeconds, [switch]$SkipHttpErrorCheck
                        )
                        if ($Uri -ne 'https://purview.microsoft.com/') { throw 'Unexpected refresh destination.' }
                        $PSBoundParameters.Uri = $script:refreshTestEndpoint
                        try {
                            Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -NoProxy
                        }
                        finally {
                            $script:refreshTestReceivedCookie = $WebSession.Cookies.GetCookies($script:refreshTestEndpoint)['XSRF-TOKEN'].Value
                        }
                    }

                    $before = [uri]::new($Endpoint, '/before')
                    $null = Microsoft.PowerShell.Utility\Invoke-WebRequest -Uri $before -WebSession $session -NoProxy -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
                    $failure = try { $null = Update-PurviewConnectionSettings } catch { $_ }
                    $probe = [uri]::new($Endpoint, '/probe')
                    $null = Microsoft.PowerShell.Utility\Invoke-WebRequest -Uri $probe -WebSession $session -NoProxy -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
                    [pscustomobject]@{
                        ErrorId = $failure.FullyQualifiedErrorId
                        StagedCookie = $script:refreshTestReceivedCookie
                        OriginalJar = [object]::ReferenceEquals($session.Cookies, $jar)
                        PortalCookie = $session.Cookies.GetCookies([uri]'https://purview.microsoft.com/')['XSRF-TOKEN'].Value
                        SovereignCookie = $session.Cookies.GetCookies([uri]'https://purview.microsoft.us/')['sovereign'].Value
                        ClientVersion = $script:purviewPortalConnection.ClientVersion
                        Refreshed = $script:purviewPortalConnection.RefreshedAt -gt [datetime]::MinValue
                    }
                }
                finally { $session.Dispose() }
            } $Endpoint
        }

        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        try {
            $listener.Start()
            $endpoint = 'http://127.0.0.1:{0}/refresh' -f $listener.LocalEndpoint.Port
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($exercise.ToString()).AddArgument($manifest).AddArgument($endpoint)
            $operation = $runner.BeginInvoke()
            $timeout = [timespan]::FromSeconds(8)
            $replacement = if ($Accepted) { 'rotated' } else { 'poisoned' }
            foreach ($path in '/before', '/refresh', '/probe') {
                $client = $listener.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
                try {
                    $stream = $client.GetStream()
                    $stream.ReadTimeout = 5000
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 1024, $true)
                    try {
                        $reader.ReadLine() | Should -BeExactly "GET $path HTTP/1.1"
                        $wireHeaders = @{}
                        while ($line = $reader.ReadLine()) {
                            $name, $value = $line -split ':\s*', 2
                            $wireHeaders[$name] = $value
                        }
                        $wireCookies = $wireHeaders['Cookie'] -split '; '
                        $wireCookies | Should -Contain 'unrelated=kept'
                        if ($Accepted -and $path -eq '/probe') {
                            $wireCookies | Should -Contain 'XSRF-TOKEN=rotated'
                            $wireCookies | Should -Not -Contain 'retired=old'
                        }
                        else {
                            $wireCookies | Should -Contain 'XSRF-TOKEN=original'
                            $wireCookies | Should -Contain 'retired=old'
                        }
                    }
                    finally { $reader.Dispose() }

                    $lines = @(if ($path -eq '/refresh') {
                        "HTTP/1.1 $Status"
                        'Location: /unexpected'
                        "Set-Cookie: XSRF-TOKEN=$replacement; Path=/"
                        'Set-Cookie: retired=gone; Max-Age=0; Path=/'
                    }
                    else { 'HTTP/1.1 200 OK' })
                    $lines += 'Content-Length: 0', 'Connection: close', '', ''
                    $bytes = [Text.Encoding]::ASCII.GetBytes($lines -join "`r`n")
                    $stream.Write($bytes, 0, $bytes.Length)
                }
                finally { $client.Dispose() }
            }

            $operation.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
            $receipt = $runner.EndInvoke($operation)
            $receipt.StagedCookie | Should -Be $replacement
            $receipt.PortalCookie | Should -Be 'portal-original'
            $receipt.SovereignCookie | Should -Be 'kept'
            $receipt.ClientVersion | Should -Be '1.0'
            if ($Accepted) {
                $receipt.ErrorId | Should -BeNullOrEmpty
                $receipt.OriginalJar | Should -BeFalse
                $receipt.Refreshed | Should -BeTrue
            }
            else {
                $receipt.ErrorId | Should -BeLike 'PurviewConnectionRefreshFailed*'
                $receipt.OriginalJar | Should -BeTrue
                $receipt.Refreshed | Should -BeFalse
            }
            $listener.Pending() | Should -BeFalse
        }
        finally {
            $listener.Stop()
            $runner.Dispose()
        }
    }
}

Describe 'Purview proxy and admin HTTP failures' {
    It 'dispatches an ordinary proxy PATCH once and suppresses sensitive response headers' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.MaximumRedirection = 5
            $session.MaximumRetryCount = 3
            Mock Invoke-PurviewSessionWebRequest {
                $Request.MaximumRedirection | Should -Be 0
                $Request.MaximumRetryCount | Should -Be 0
                [pscustomobject]@{
                    StatusCode = 302
                    Headers = @{ Location = 'redirect-canary'; 'Set-Cookie' = 'cookie-canary' }
                }
            }
            try {
                $failure = {
                    Invoke-PurviewProxyRequest -Path '/synthetic/fixture' -Method Patch -WebSession $session -RawResponse
                } | Should -Throw 'Purview apiproxy request failed for Patch. HTTP 302.' -PassThru
                $failure.ToString() | Should -Not -Match 'redirect-canary|cookie-canary'
                Should -Invoke Invoke-PurviewSessionWebRequest -Exactly -Times 1
            }
            finally {
                $session.Dispose()
            }
        }
    }

    It 'attaches HTTP <Status> to a sanitized admin read failure' -ForEach @(
        @{ Status = 401 }
        @{ Status = 403 }
        @{ Status = 404 }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Status = $Status } {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = $Status; Content = 'private payload' } }
            try {
                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/' -ClientPage 'fixture' -TenantId 'test' -WebSession $session
                } | Should -Throw "Purview admin InvokeCommand request failed for Get-RetentionPolicy. HTTP $Status." -PassThru
                $failure.Exception.Data['StatusCode'] | Should -BeOfType ([int])
                $failure.Exception.Data['StatusCode'] | Should -Be $Status
            }
            finally {
                $session.Dispose()
            }
        }
    }
}

Describe 'Strict Purview response parsing' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected route.' }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { throw 'Unexpected proxy request.' }
    }

    It 'lists only policies with an explicitly false Disabled flag under EnabledOnly' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ResultData = @(
                [pscustomobject]@{ Name = 'enabled'; Disabled = 'false'; NotificationEnabled = 'false'; IsSystemRule = '0' }
                [pscustomobject]@{ Name = 'missing' }
                [pscustomobject]@{ Name = 'malformed'; Disabled = '0' }
                [pscustomobject]@{ Name = 'disabled'; Disabled = 'true' }
            ) }
        } -ParameterFilter { $Name -eq 'GetProtectionAlert' }

        $policies = @(Get-PurviewAlertPolicy)
        $policies | Should -HaveCount 4
        ($policies | Where-Object Enabled).Name | Should -Be 'enabled'
        $policies[0].NotificationEnabled | Should -BeFalse
        $policies[0].IsSystemRule | Should -BeFalse
        $enabled = @(Get-PurviewAlertPolicy -EnabledOnly)
        $enabled | Should -HaveCount 1
        $enabled[0].Name | Should -Be 'enabled'
    }

    It 'interprets only explicit true for permission values <Value>' -ForEach @(
        @{ Value = 'Denied'; Expected = $false }
        @{ Value = '0'; Expected = $false }
        @{ Value = @{ Allowed = $true }; Expected = $false }
        @{ Value = 'true'; Expected = $true }
        @{ Value = $true; Expected = $true }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ Allowed = $Value } }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { [pscustomobject]@{ Allowed = $Value } }
        (Test-PurviewRoleGroupPermission -Permission Get).Allowed | Should -Be $Expected
        (Test-PurviewAdaptiveScopePermission).Allowed | Should -Be $Expected
        (Test-PurviewAdministrativeUnitPermission).Allowed | Should -Be $Expected
    }

    It 'continues <Command> after a malformed priority' -ForEach @(
        @{ Command = 'Get-PurviewInformationBarrierPolicy' }
        @{ Command = 'Get-PurviewAdaptiveScope' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                ResultData = @(
                    [pscustomobject]@{ Name = 'malformed'; Priority = 'NotSet' }
                    [pscustomobject]@{ Name = 'valid'; Priority = '42' }
                    [pscustomobject]@{ Name = 'missing' }
                )
            }
        }
        $rows = @(& $Command)
        $rows | Should -HaveCount 3
        $rows[0].Priority | Should -BeNullOrEmpty
        $rows[1].Priority | Should -BeOfType ([int])
        $rows[1].Priority | Should -Be 42
        $rows[2].Priority | Should -BeNullOrEmpty
    }

    It 'parses direct and inverted records management flags' {
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                value = switch ($Name) {
                    'GetRecordsManagementAdvancedRecordVersioningDisabled' { 'false' }
                    'GetRecordsManagementAllowKeepLabelDeletionSharePoint' { 'true' }
                    'GetRecordsManagementAllowKeepLabelDeletionOneDrive' { 'false' }
                    'GetRecordsManagementMetadataEditBlockingEnabled' { '0' }
                }
            }
        }

        $settings = Get-PurviewRecordsManagementSetting
        $settings.EnableRecordVersioning | Should -BeTrue
        $settings.AllowDeletionOnSharePoint | Should -BeTrue
        $settings.AllowDeletionOnOneDrive | Should -BeFalse
        $settings.AllowEditingRecordProperties | Should -BeFalse
    }

    It 'parses device flags without PowerShell truthiness' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'fixture'; IsDlpEnabled = 'false'; HasDlpValidUpn = '0'; IsDlpNetworkAgentStarted = 'true' }
        }

        $device = Get-PurviewDevice
        $device.IsDlpEnabled | Should -BeFalse
        $device.HasValidUpn | Should -BeNullOrEmpty
        $device.IsNetworkAgentStarted | Should -BeTrue
    }
}
