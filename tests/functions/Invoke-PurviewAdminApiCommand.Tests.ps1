Describe 'Invoke-PurviewAdminApiCommand' {
    BeforeEach {
        Mock Invoke-WebRequest -ModuleName PurviewInternals { throw 'Unexpected web request.' }
        Mock Invoke-PurviewBrowserContextRequest -ModuleName PurviewInternals { throw 'Unexpected browser request.' }
    }

    AfterEach {
        Should -Invoke Invoke-PurviewBrowserContextRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'posts the requested admin cmdlet to the tenant-scoped InvokeCommand endpoint' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId = '11111111-1111-1111-1111-111111111111'
            }

            Mock Get-PurviewPortalRequestHeader {
                @{
                    Referer        = 'https://purview.microsoft.com/datalifecyclemanagement/exchange/retentionpolicies'
                    'x-clientpage' = 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
                    'x-xsrf-token' = 'xsrf-value'
                    'request-id'   = '|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                    'x-tid'        = '11111111-1111-1111-1111-111111111111'
                }
            }

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Headers = @{
                        'Content-Type' = 'application/json'
                    }
                    Content = '{"value":[{"Name":"Default MRM Policy"}]}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/11111111-1111-1111-1111-111111111111/InvokeCommand' -and
                $Method -eq 'Post' -and
                $ContentType -eq 'application/json' -and
                $Body -match 'Get-RetentionPolicy'
            }

            $result = Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/datalifecyclemanagement/exchange/retentionpolicies' -ClientPage 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
            $result.value[0].Name | Should -Be 'Default MRM Policy'
        }
    }

    It 'adds cmdlet parameters and additional headers when provided' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.MaximumRetryCount = 3
            $script:purviewPortalSession.MaximumRedirection = 10
            $script:purviewPortalSession.UserAgent = 'Synthetic-UA'
            $script:purviewPortalSession.Headers['x-client-test'] = 'synthetic-header'
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId = '11111111-1111-1111-1111-111111111111'
            }

            Mock Get-PurviewPortalRequestHeader {
                @{
                    Referer        = 'https://purview.microsoft.com/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings'
                    'x-clientpage' = 'settings_appview@scc-runtime'
                    'x-xsrf-token' = 'xsrf-value'
                    'request-id'   = '|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                    'x-tid'        = '11111111-1111-1111-1111-111111111111'
                }
            }

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{
                        'Content-Type' = 'application/json'
                    }
                    Content = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Headers['x-servicetype'] -eq 'Ucc' -and
                $Body -match 'Set-PolicyConfig' -and
                $Body -match 'DlpRemovableMediaGroups'
            }

            $result = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -Parameters @{ DlpRemovableMediaGroups = '{"groups":[]}' } -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            $result.status | Should -Be 'ok'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $MaximumRedirection -eq 0 -and $MaximumRetryCount -eq 0 -and
                $WebSession.MaximumRedirection -eq 0 -and $WebSession.MaximumRetryCount -eq 0 -and
                $WebSession -ne $script:purviewPortalSession -and
                $WebSession.Cookies -eq $script:purviewPortalSession.Cookies -and
                $WebSession.UserAgent -eq 'Synthetic-UA' -and
                $WebSession.Headers['x-client-test'] -eq 'synthetic-header'
            }
            $script:purviewPortalSession.MaximumRetryCount | Should -Be 3
            $script:purviewPortalSession.MaximumRedirection | Should -Be 10
        }
    }

    Context 'request failures' {
        BeforeEach {
            InModuleScope PurviewInternals {
                $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
                $script:purviewPortalConnection = [pscustomobject]@{
                    TenantId           = '11111111-1111-1111-1111-111111111111'
                    BrowserProfilePath = 'synthetic-profile'
                }
            }
            Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals {
                @{ 'request-id' = '|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' }
            }
        }

        It 'does not infer rejection handling from the name <Backend>' -ForEach @(
            @{ Backend = 'New-JitConfiguration' }
            @{ Backend = 'Set-JitConfiguration' }
            @{ Backend = 'Remove-JitConfiguration' }
            @{ Backend = 'Set-PolicyConfig' }
        ) {
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"ResultStatus":"Failed"}'
                }
            }
            InModuleScope PurviewInternals -Parameters @{ Backend = $Backend } {
                param($Backend)
                $response = Invoke-PurviewAdminApiCommand -CmdletName $Backend -RefererPath '/settings' -ClientPage 'settings'
                $response.ResultStatus | Should -BeExactly 'Failed'
            }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                !$Headers.ContainsKey('Origin')
            }
        }

        It 'raises a redacted terminating error when Set-PolicyConfig reports <Case>' -ForEach @(
            @{ Case = 'failure status'; Content = '{"ResultStatus":"Failed","Message":"synthetic-private-detail"}' }
            @{ Case = 'top-level error message'; Content = '{"ErrorMessage":"synthetic-private-detail"}' }
            @{ Case = 'string error data'; Content = '{"ErrorData":"synthetic-private-detail"}' }
            @{ Case = 'structured error data'; Content = '{"ErrorData":{"ErrorMessage":"synthetic-private-detail"}}' }
            @{ Case = 'OData error'; Content = '{"error":{"code":"InvalidArgument","message":"synthetic-private-detail"},"value":[]}' }
        ) {
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = $Content
                }
            }

            $failure = InModuleScope PurviewInternals {
                {
                    Invoke-PurviewPolicyConfigWrite -Parameters @{} -ErrorAction SilentlyContinue
                } | Should -Throw -ErrorId 'PurviewPolicyConfigWriteRejected' -PassThru
            }

            $failure.Exception.Message | Should -BeExactly 'Purview reported that Set-PolicyConfig failed.'
            $failure.TargetObject | Should -BeNullOrEmpty
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        }

        It 'preserves an empty successful Set-PolicyConfig response for <Page>' -ForEach @(
            @{ Page = 'EndpointDlpSettings'; Options = @{} }
            @{ Page = 'DeviceDiagnosticsSettings'; Options = @{ SettingId = 'DeviceDiagnosticsSettings' } }
            @{ Page = 'FileQuarantine'; Options = @{ SettingId = 'FileQuarantine' } }
            @{ Page = 'UserbasedAggregation'; Options = @{ SettingId = 'UserbasedAggregation' } }
        ) {
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = ''
                }
            }
            InModuleScope PurviewInternals -Parameters @{ Options = $Options } {
                param($Options)
                Invoke-PurviewPolicyConfigWrite -Parameters @{} @Options | Should -BeExactly ''
            }
            Should -Invoke Get-PurviewPortalRequestHeader -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $RefererPath -ceq "/settings/application-settings/datalossprevention?settingid=$Page" -and
                    $ClientPage -ceq 'settings_appview@scc-runtime'
            }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Headers.Origin -ceq 'https://purview.microsoft.com' -and $Headers['x-servicetype'] -ceq 'Ucc'
            }
        }

        It 'keeps an HTTP error body out of shell history and preserves prior errors' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    if (-not $SkipHttpErrorCheck) {
                        Write-Error 'synthetic-http-error-body' -ErrorAction Stop
                    }
                    [pscustomobject]@{ StatusCode = 500; Content = 'synthetic-http-error-body' }
                }

                Write-Error 'synthetic-unrelated-history' -ErrorAction SilentlyContinue
                $priorError = $global:Error[0]
                $priorHistory = @($global:Error)
                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings' -RawResponse
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown' -PassThru

                $failure.Exception.Message | Should -Match 'HTTP 500'
                $newHistory = @($global:Error | Where-Object { $priorHistory -notcontains $_ })
                ($newHistory | Get-Error | Out-String) | Should -Not -Match 'synthetic-http-error-body'
                $global:Error.Contains($priorError) | Should -BeTrue
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter { $SkipHttpErrorCheck }
            }
        }

        It 'reports an unknown write outcome after an HTTP 500 with a browser profile configured' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::InternalServerError)
                    $response.RequestMessage = [System.Net.Http.HttpRequestMessage]::new(
                        [System.Net.Http.HttpMethod]::Post, 'https://purview.microsoft.com/synthetic'
                    )
                    $response.RequestMessage.Headers.Add('Authorization', 'Bearer synthetic-auth')
                    $response.RequestMessage.Content = [System.Net.Http.StringContent]::new('synthetic-request-body')
                    $response.Content = [System.Net.Http.StringContent]::new('synthetic-response-body')
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('synthetic-response-body', $response)
                }

                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown' -PassThru

                $failure.Exception.Message | Should -Match 'Set-PolicyConfig.*Check the affected object or job in Purview before retrying'
                $failure.Exception.Message | Should -Match 'Client request ID \|a{32}\.b{32}'
                $failure.Exception.Message | Should -Match 'HTTP 500'
                $failure.Exception.InnerException | Should -BeNullOrEmpty
                (Get-Error -InputObject $failure | Out-String) | Should -Not -Match 'synthetic-auth|synthetic-request-body|synthetic-response-body'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'reports an unknown outcome after a write timeout and omits an invalid request ID' {
            InModuleScope PurviewInternals {
                $script:purviewPortalConnection.BrowserProfilePath = $null
                Mock Invoke-WebRequest { throw [System.TimeoutException]::new('synthetic-transport-detail') }

                $additionalHeaders = @{ 'request-id' = 'synthetic-private-value' }
                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'New-AdaptiveScope' -RefererPath '/settings' -ClientPage 'settings' -AdditionalHeaders $additionalHeaders
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown' -PassThru

                $failure.Exception.Message | Should -Not -Match 'Client request ID|synthetic-transport-detail|synthetic-private-value'
                $failure.Exception.InnerException | Should -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'reports an unknown outcome when a write returns unexpected HTML' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'text/html' }; Content = '<html>Unexpected page</html>' }
                }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Remove-AdaptiveScope' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'fails closed for invalid JSON on both writes and reads' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{synthetic-private-detail}' }
                }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown'
                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw 'Purview admin InvokeCommand request failed for Get-RetentionPolicy.' -PassThru
                $failure.Exception.InnerException | Should -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Exactly -Times 2
            }
        }

        It 'keeps empty JSON responses and plain text responses valid' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 204; Headers = @{ 'Content-Type' = 'application/json' }; Content = '' }
                }
                Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings' |
                    Should -BeNullOrEmpty

                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'text/plain' }; Content = 'success' }
                }
                Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings' |
                    Should -BeExactly 'success'
            }
        }

        It 'reports a read transport failure with a redacted diagnostic' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest { throw 'Synthetic read failure' }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw 'Purview admin InvokeCommand request failed for Get-RetentionPolicy.'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'surfaces header validation failures before dispatching a write' {
            InModuleScope PurviewInternals {
                Mock Get-PurviewPortalRequestHeader { throw 'Synthetic missing XSRF-TOKEN' }

                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw 'Synthetic missing XSRF-TOKEN' -PassThru
                $failure.FullyQualifiedErrorId | Should -Not -Match 'PurviewAdminCommandOutcomeUnknown'
                Should -Invoke Invoke-WebRequest -Exactly -Times 0
            }
        }
    }
}

Describe 'A public Purview write with an unknown outcome' {
    It 'stops the caller before readback for <Preference>' -ForEach @(
        @{ Preference = 'the default ErrorAction'; Action = $null }
        @{ Preference = 'ErrorAction Stop'; Action = 'Stop' }
        @{ Preference = 'ErrorAction Continue'; Action = 'Continue' }
        @{ Preference = 'ErrorAction SilentlyContinue'; Action = 'SilentlyContinue' }
        @{ Preference = 'ErrorAction Ignore'; Action = 'Ignore' }
    ) {
        $exercise = {
            param($ManifestPath, $Action)

            $counts = @{ Reads = 0; Writes = 0 }
            Set-Variable -Name PurviewTestCounts -Value $counts -Scope Global
            $module = Import-Module $ManifestPath -PassThru -ErrorAction Stop
            & $module {
                param($Counts)
                $script:purviewTestCounts = $Counts
                $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-tenant' }
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()

                function script:Invoke-PurviewRegisteredRoute {
                    $script:purviewTestCounts.Reads++
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            WhenChangedUTC = '2026-01-02T03:04:05Z'
                            SiteGroupsPsws = @()
                            EndpointDlpGlobalSettingsPsws = @()
                            SpoQuarantineFileSettings = [pscustomobject]@{
                                SpoQuarantineLocation = 'https://example.test/old'
                                SpoQuarantineText = 'synthetic-message'
                            }
                        })
                    }
                }

                function script:Get-PurviewPortalRequestHeader {
                    @{}
                }

                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The stub accepts the transport arguments and always throws a timeout.')]
                    param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRetryCount, $MaximumRedirection, $SkipHttpErrorCheck)
                    $script:purviewTestCounts.Writes++
                    Write-Debug 'synthetic-write-wire-detail'
                    throw [System.TimeoutException]::new('synthetic-timeout')
                }
            } $counts

            $parameters = @{ Location = 'https://example.test/new'; PassThru = $true; Confirm = $false; Debug = $true }
            if ($Action) {
                $parameters.ErrorAction = $Action
            }
            Set-PurviewDlpFileQuarantineSetting @parameters
        }

        # The isolated invocation has no try/catch around the public call.
        $runner = [powershell]::Create()
        try {
            $manifestPath = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($exercise.ToString()).AddArgument($manifestPath).AddArgument($Action)
            $output = @()
            $invocationFailure = $null
            try {
                $output = @($runner.Invoke())
            }
            catch {
                $invocationFailure = $_.Exception.InnerException
            }

            $state = $runner.Runspace.SessionStateProxy
            $counts = $state.GetVariable('PurviewTestCounts')
            $counts.Reads | Should -Be 1
            $counts.Writes | Should -Be 1
            $output | Should -HaveCount 0
            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            if ($invocationFailure -is [System.Management.Automation.IContainsErrorRecord]) {
                $errorIds += $invocationFailure.ErrorRecord.FullyQualifiedErrorId
            }
            ($errorIds -join ' ') | Should -Match '\bPurviewAdminCommandOutcomeUnknown\b'
            ($runner.Streams.Debug.Message -join ' ') | Should -Not -Match 'synthetic-write-wire-detail'
        }
        finally {
            $runner.Dispose()
        }
    }
}

Describe 'Purview authenticated request diagnostics with the native web cmdlet' {
    It 'removes a caught HTTP transport record from <Surface> error history' -ForEach @(
        @{ Surface = 'Admin readback' }
        @{ Surface = 'Proxy' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ RequestSurface = $Surface } {
            param($RequestSurface)

            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-transport-xsrf', '/', 'purview.microsoft.com'))
                Mock Invoke-WebRequest {
                    $httpResponse = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::InternalServerError)
                    $httpResponse.RequestMessage = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post, [uri]$Uri)
                    $httpResponse.RequestMessage.Headers.Add('x-xsrf-token', $Headers['x-xsrf-token'])
                    $httpResponse.Content = [Net.Http.StringContent]::new('synthetic-transport-body')
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('synthetic-transport-body', $httpResponse)
                }

                Write-Error 'synthetic-previous-error' -ErrorAction SilentlyContinue
                $history = Get-Variable -Name Error -Scope Global -ValueOnly
                $priorError = $history[0]
                $priorHistory = @($history)
                $isProxyRequest = $RequestSurface -eq 'Proxy'
                $failure = {
                    if ($isProxyRequest) {
                        Invoke-PurviewProxyRequest -Path '/di/find/DlpCompliancePolicy' -WebSession $session -Debug
                    }
                    else {
                        Invoke-PurviewAdminApiCommand -CmdletName 'Get-DlpCompliancePolicy' -RefererPath '/' -ClientPage '/' -TenantId synthetic -WebSession $session -Debug
                    }
                } | Should -Throw '*HTTP 500.' -PassThru

                $newHistory = @($history | Where-Object { $priorHistory -notcontains $_ })
                (($newHistory + @($failure)) | Get-Error | Out-String) | Should -Not -Match 'synthetic-transport-xsrf|synthetic-transport-body'
                @($newHistory | Where-Object { $_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException] }) | Should -BeNullOrEmpty
                $history.Contains($priorError) | Should -BeTrue
            }
            finally {
                $session.Dispose()
            }
        }
    }

    It 'handles <Status> on <Surface> with wire debug set to <WireDebug>' -ForEach @(
        @{ Surface = 'Admin write'; Status = 307; WireDebug = $false }
        @{ Surface = 'Admin write'; Status = 429; WireDebug = $false }
        @{ Surface = 'Admin write'; Status = 500; WireDebug = $false }
        @{ Surface = 'Admin write'; Status = 307; WireDebug = $true }
        @{ Surface = 'Admin write'; Status = 429; WireDebug = $true }
        @{ Surface = 'Admin write'; Status = 500; WireDebug = $true }
        @{ Surface = 'Admin write'; Status = 0; WireDebug = $true }
        @{ Surface = 'Admin readback'; Status = 307; WireDebug = $true }
        @{ Surface = 'Admin readback'; Status = 500; WireDebug = $true }
        @{ Surface = 'Proxy'; Status = 500; WireDebug = $true }
    ) {
        $invoke = {
            param($ManifestPath, $LoopbackUri, $EnableDebug, $Surface)

            $module = Import-Module $ManifestPath -PassThru -ErrorAction Stop
            & $module {
                param($Uri, $WireDebug, $RequestSurface)

                $script:SyntheticLoopbackUri = $Uri
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType,
                        $MaximumRedirection, $MaximumRetryCount, $SkipHttpErrorCheck, $AllowInsecureRedirect)
                    $PSBoundParameters.Uri = $script:SyntheticLoopbackUri
                    Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -NoProxy -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
                }

                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $session.Cookies.Add([uri]'https://purview.microsoft.com/', [System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic-purview-xsrf-canary'))
                $session.Cookies.Add($Uri, [System.Net.Cookie]::new('sccauth', 'synthetic-purview-cookie-canary'))
                $parameters = @{
                    CmdletName  = 'Set-PolicyConfig'
                    RefererPath = '/settings'
                    ClientPage  = 'settings'
                    TenantId    = 'synthetic-tenant'
                    WebSession  = $session
                    Parameters  = @{ Value = 'synthetic-purview-write-canary' }
                    Debug       = $WireDebug
                }
                $DebugPreference = if ($WireDebug) { 'Continue' } else { 'SilentlyContinue' }
                Write-Debug 'synthetic-purview-debug-control'
                $before = @($global:Error)
                $failure = $null
                $response = $null
                try {
                    if ($RequestSurface -eq 'Proxy') {
                        $response = Invoke-PurviewProxyRequest -Path '/di/find/DlpCompliancePolicy' -WebSession $session -Debug:$WireDebug
                    }
                    else {
                        if ($RequestSurface -eq 'Admin readback') {
                            $parameters.CmdletName = 'Get-DlpCompliancePolicy'
                        }
                        $response = Invoke-PurviewAdminApiCommand @parameters
                    }
                }
                catch {
                    $failure = $_
                }
                finally {
                    $session.Dispose()
                }

                $newHistory = @($global:Error | Where-Object { $before -notcontains $_ })
                $canaryPattern = 'synthetic-purview-(?:xsrf|cookie|write|response)-canary'
                $historyText = $newHistory | ForEach-Object { Get-Error -InputObject $_ } | Out-String
                [pscustomobject]@{
                    ReturnedResult = $null -ne $response
                    ErrorId        = $failure.FullyQualifiedErrorId
                    Message        = $failure.Exception.Message
                    EmittedCanary  = [bool]($failure -and (Get-Error -InputObject $failure | Out-String) -match $canaryPattern)
                    HistoryCanary  = $historyText -match $canaryPattern
                    RequestInHistory = [bool]($newHistory | Where-Object {
                        $_.TargetObject -is [System.Net.Http.HttpRequestMessage] -or
                        $_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException]
                    })
                }
            } $LoopbackUri $EnableDebug $Surface
        }

        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $redirectListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        $client = $null
        $reader = $null
        try {
            $listener.Start()
            $redirectListener.Start()
            $redirectPort = ([System.Net.IPEndPoint]$redirectListener.LocalEndpoint).Port
            $uri = [uri]('http://127.0.0.1:{0}/invoke' -f ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port)
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($invoke.ToString()).AddArgument($manifest).AddArgument($uri).AddArgument($WireDebug).AddArgument($Surface)
            $operation = $runner.BeginInvoke()
            $client = $listener.AcceptTcpClientAsync().WaitAsync([timespan]::FromSeconds(8)).GetAwaiter().GetResult()
            $stream = $client.GetStream()
            $stream.ReadTimeout = 5000
            $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
            $expectedMethod = if ($Surface -eq 'Proxy') { 'GET' } else { 'POST' }
            $reader.ReadLine() | Should -Be "$expectedMethod /invoke HTTP/1.1"
            $requestHeaders = @{}
            while ($line = $reader.ReadLine()) {
                $name, $value = $line -split ':', 2
                $requestHeaders[$name] = $value.Trim()
            }
            $requestHeaders['x-xsrf-token'] | Should -BeExactly 'synthetic-purview-xsrf-canary'
            $requestHeaders['Cookie'] | Should -Match 'sccauth=synthetic-purview-cookie-canary'
            if ($Surface -ne 'Proxy') {
                $length = [int]$requestHeaders['Content-Length']
                $length | Should -BeGreaterThan 0
                $length | Should -BeLessThan 2048
                $body = [char[]]::new($length)
                $reader.ReadBlock($body, 0, $length) | Should -Be $length
                if ($Surface -eq 'Admin readback') {
                    ($body -join '') | Should -Match 'Get-DlpCompliancePolicy'
                }
                else {
                    ($body -join '') | Should -Match 'synthetic-purview-write-canary'
                }
            }

            $responseBody = 'synthetic-purview-response-canary'
            # Status 0 simulates a transport failure by dropping the advertised response body.
            $responseCode = if ($Status) { $Status } else { 200 }
            $responseHeaders = @(
                "HTTP/1.1 $responseCode Synthetic"
                'Content-Type: text/plain'
                "Content-Length: $($responseBody.Length)"
                'Connection: close'
                if ($Status -eq 307) { "Location: http://127.0.0.1:$redirectPort/replay" }
            )
            $lineEnd = [string][char]13 + [char]10
            $wireResponse = ($responseHeaders -join $lineEnd) + $lineEnd + $lineEnd
            if ($Status) { $wireResponse += $responseBody }
            $bytes = [System.Text.Encoding]::ASCII.GetBytes($wireResponse)
            $stream.Write($bytes, 0, $bytes.Length)
            $client.Dispose()

            $operation.AsyncWaitHandle.WaitOne([timespan]::FromSeconds(8)) | Should -BeTrue
            $results = $runner.EndInvoke($operation)
            $listener.Pending() | Should -BeFalse
            $redirectListener.Pending() | Should -BeFalse
            $results | Should -HaveCount 1
            $result = $results[0]
            $result.ReturnedResult | Should -BeFalse
            if ($Surface -eq 'Admin write') {
                $result.ErrorId | Should -BeExactly 'PurviewAdminCommandOutcomeUnknown'
            }
            $result.EmittedCanary | Should -BeFalse
            if ($Status) {
                $result.Message | Should -Match "HTTP $Status\."
            }
            $result.HistoryCanary | Should -BeFalse
            $result.RequestInHistory | Should -BeFalse
            $debugText = $runner.Streams.Debug.Message -join ' '
            ($debugText -match 'synthetic-purview-debug-control') | Should -Be $WireDebug
            $debugText | Should -Not -Match 'synthetic-purview-(?:xsrf|cookie|write|response)-canary'
        }
        finally {
            if ($reader) { $reader.Dispose() }
            if ($client) { $client.Dispose() }
            $listener.Stop()
            $redirectListener.Stop()
            $runner.Dispose()
        }
    }
}
