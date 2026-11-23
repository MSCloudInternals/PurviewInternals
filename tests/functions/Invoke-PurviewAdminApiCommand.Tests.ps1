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
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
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
                @{ 'request-id' = 'synthetic-request-id' }
            }
        }

        It 'reports an unknown write outcome after an HTTP 500 with a browser profile configured' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::InternalServerError)
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Synthetic HTTP 500', $response)
                }

                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown,Invoke-PurviewAdminApiCommand' -PassThru

                $failure.Exception.Message | Should -Match 'Set-PolicyConfig.*Check the affected object or job in Purview before retrying'
                $failure.Exception.Message | Should -Match 'Client request ID synthetic-request-id'
                $failure.Exception.InnerException.Response.StatusCode | Should -Be ([System.Net.HttpStatusCode]::InternalServerError)
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'reports an unknown outcome after a write timeout even without a browser profile' {
            InModuleScope PurviewInternals {
                $script:purviewPortalConnection.BrowserProfilePath = $null
                Mock Invoke-WebRequest { throw [System.TimeoutException]::new('Synthetic timeout') }

                $failure = {
                    Invoke-PurviewAdminApiCommand -CmdletName 'New-AdaptiveScope' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown,Invoke-PurviewAdminApiCommand' -PassThru

                $failure.Exception.InnerException | Should -BeOfType ([System.TimeoutException])
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'reports an unknown outcome when a write returns unexpected HTML' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ Headers = @{ 'Content-Type' = 'text/html' }; Content = '<html>Unexpected page</html>' }
                }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Remove-AdaptiveScope' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown,Invoke-PurviewAdminApiCommand'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
        }

        It 'fails closed for invalid write JSON and preserves the read response' {
            InModuleScope PurviewInternals {
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ Headers = @{ 'Content-Type' = 'application/json' }; Content = '{invalid}' }
                }

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw -ErrorId 'PurviewAdminCommandOutcomeUnknown,Invoke-PurviewAdminApiCommand'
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

                {
                    Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings' -ClientPage 'settings'
                } | Should -Throw 'Synthetic missing XSRF-TOKEN'
                Should -Invoke Invoke-WebRequest -Exactly -Times 0
            }
        }
    }
}
