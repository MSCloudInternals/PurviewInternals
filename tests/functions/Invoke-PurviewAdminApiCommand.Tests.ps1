Describe 'Invoke-PurviewAdminApiCommand' {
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
        }
    }

    It 'falls back to a browser-context request for write cmdlets when the PowerShell transport fails' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.UserAgent = 'Mozilla/5.0'
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId           = '11111111-1111-1111-1111-111111111111'
                BrowserPath        = 'C:\Program Files\Microsoft\Edge\Application\msedge.exe'
                BrowserProfilePath = 'C:\PurviewBrowserProfile'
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
                throw 'Response status code does not indicate success: 500 (Internal Server Error).'
            } -ParameterFilter {
                $Body -match 'Set-PolicyConfig'
            }

            Mock Invoke-PurviewBrowserContextRequest {
                [pscustomobject]@{
                    StatusCode  = 200
                    ContentType = 'application/json'
                    Body        = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Method -eq 'Post' -and
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/11111111-1111-1111-1111-111111111111/InvokeCommand'
            }

            $result = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -Parameters @{ DlpRemovableMediaGroups = '{"groups":[]}' } -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            $result.status | Should -Be 'ok'
        }
    }
}
