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
        Mock Get-PurviewSpoPolicyHeader -ModuleName PurviewInternals { @{} }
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
        $device.HasValidUpn | Should -BeFalse
        $device.IsNetworkAgentStarted | Should -BeTrue
    }
}
