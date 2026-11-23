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

        It 'fails closed for invalid write JSON and preserves the read response' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{invalid}' }
                }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown'
                Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings' |
                    Should -Be '{invalid}'
                Should -Invoke Invoke-WebRequest -Exactly -Times 2
            }
        }

        It 'keeps the original transport diagnostic for a read' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest { throw 'Synthetic read failure' }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Get-RetentionPolicy' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw '*request failed for Get-RetentionPolicy*Synthetic read failure'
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

            $global:PurviewTestReads = 0
            $global:PurviewTestWrites = 0
            $module = Import-Module $ManifestPath -PassThru -ErrorAction Stop
            & $module {
                $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-tenant' }
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()

                function script:Get-PurviewDlpFileQuarantineSetting {
                    param($TenantId)
                    $global:PurviewTestReads++
                    [pscustomobject]@{ Location = 'https://example.test/old'; Message = 'synthetic-message' }
                }

                function script:Get-PurviewPortalRequestHeader {
                    @{}
                }

                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRetryCount, $MaximumRedirection, $SkipHttpErrorCheck)
                    $global:PurviewTestWrites++
                    Write-Debug 'synthetic-write-wire-detail'
                    throw [System.TimeoutException]::new('synthetic-timeout')
                }
            }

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
            $state.GetVariable('PurviewTestReads') | Should -Be 1
            $state.GetVariable('PurviewTestWrites') | Should -Be 1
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
