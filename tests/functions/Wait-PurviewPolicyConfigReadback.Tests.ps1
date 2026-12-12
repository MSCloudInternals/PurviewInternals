Describe 'Endpoint DLP PolicyConfig write confirmation' {
    It 'confirms <Command> with <Scenario>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $false; Scenario = 'an immediate match'; MatchAt = 1 }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'delayed persistence'; MatchAt = 3 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'delayed persistence on the last attempt'; MatchAt = 5 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'persistent stale readback'; MatchAt = 6 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'empty envelope before an explicitly empty settings list'; MatchAt = 2; EmptyEnvelope = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'a stale exact native row on every attempt'; MatchAt = 6; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'a stale exact native row that disappears on the last attempt'; MatchAt = 5; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a stale exact native row on every attempt'; MatchAt = 6; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a stale exact native row that disappears on the last attempt'; MatchAt = 5; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'placeholder rows on every attempt'; MatchAt = 6; UntrustedReadback = '{"EndpointDlpGlobalSettingsPsws":[null,"",{}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a placeholder list before a valid read'; MatchAt = 2; UntrustedReadback = '{"EndpointDlpGlobalSettings":"[{}]"}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'an empty PSWS list with an unsupported fallback'; MatchAt = 2; UntrustedReadback = '{"EndpointDlpGlobalSettingsPsws":[],"EndpointDlpGlobalSettings":{"Setting":"AuditFileActivity","Value":"true"}}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'an incomplete app row alongside a valid setting'; MatchAt = 2; UntrustedReadback = '{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AuditFileActivity","Value":"true"},{"Setting":"UnallowedApp","Value":"Test Editor"}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a null row alongside a valid setting'; MatchAt = 2; UntrustedReadback = '{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AuditFileActivity","Value":"true"},null]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'an explicitly empty JSON fallback'; MatchAt = 1; EmptyJsonFallback = $true }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'a stale duplicate before the confirmed row'; MatchAt = 2; Duplicate = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Setting = $Setting; Remove = $Remove; MatchAt = $MatchAt; EmptyEnvelope = $EmptyEnvelope; Duplicate = $Duplicate; UntrustedReadback = $UntrustedReadback; EmptyJsonFallback = $EmptyJsonFallback; NativeReadback = $NativeReadback } {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $script:policyConfigPostSent = $false
                $script:policyConfigReadbacks = 0
                $script:policyConfigMatchAt = $MatchAt
                $script:policyConfigRemove = $Remove
                $script:policyConfigEmptyEnvelope = $EmptyEnvelope
                $script:policyConfigDuplicate = $Duplicate
                $script:policyConfigUntrustedReadback = $UntrustedReadback
                $script:policyConfigEmptyJsonFallback = $EmptyJsonFallback
                $script:policyConfigNativeReadback = $NativeReadback
                $script:policyConfigRow = @{
                    Setting = $Setting
                    Value = 'Test Editor'
                    Executable = 'test-editor.exe'
                    FfeEnabled = 'false'
                } | ConvertTo-Json -Compress

                Mock Get-PurviewEndpointDlpPageHeader { @{} }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    if ($script:policyConfigPostSent) {
                        $script:policyConfigReadbacks++
                    }
                    $persisted = $script:policyConfigReadbacks -ge $script:policyConfigMatchAt
                    if ($script:policyConfigEmptyEnvelope -and $script:policyConfigPostSent -and -not $persisted) {
                        return [pscustomobject]@{ ResultData = @() }
                    }
                    if ($script:policyConfigPostSent -and -not $persisted -and $script:policyConfigUntrustedReadback) {
                        return [pscustomobject]@{ ResultData = @($script:policyConfigUntrustedReadback | ConvertFrom-Json) }
                    }
                    if ($persisted -and $script:policyConfigEmptyJsonFallback) {
                        return [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettings = '[]' }) }
                    }
                    $rows = @(
                        if (-not $script:policyConfigEmptyEnvelope) {
                            '{"Setting":"AuditFileActivity","Value":"true"}'
                        }
                        if ($persisted -xor $script:policyConfigRemove) {
                            $script:policyConfigRow
                        }
                        if ($script:policyConfigDuplicate -and -not $persisted) {
                            $script:policyConfigRow
                            $script:policyConfigRow.Replace('test-editor.exe', 'stale-editor.exe')
                        }
                    )
                    if ($script:policyConfigPostSent -and $script:policyConfigNativeReadback) {
                        return [pscustomobject]@{
                            ResultData = @([pscustomobject]@{
                                EndpointDlpGlobalSettings = @(
                                    [pscustomobject]@{}
                                    $rows | ForEach-Object { ConvertFrom-Json -InputObject $_ }
                                )
                            })
                        }
                    }
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            EndpointDlpGlobalSettingsPsws = $rows
                            WhenChangedUTC = '2026-01-02T03:04:05.1200000Z'
                        })
                    }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
                Mock Invoke-WebRequest {
                    $script:policyConfigPostSent = $true
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
                } -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand' }

                $arguments = @{
                    Name = 'Test Editor'
                    Executable = 'test-editor.exe'
                    TenantId = 'tenant-test'
                    Confirm = $false
                }
                if ($MatchAt -gt 5) {
                    { & $Command @arguments } |
                        Should -Throw -ErrorId 'PurviewEndpointDlpWriteUnconfirmed' -ExpectedMessage '*after 5 attempts*Check the setting in Purview before retrying*'
                }
                else {
                    $result = @(& $Command @arguments -PassThru)
                    if ($Remove) {
                        @($result | Where-Object Name -eq 'Test Editor') | Should -HaveCount 0
                    }
                    else {
                        $result | Should -HaveCount 1
                        $result[0].Executable | Should -BeExactly 'test-editor.exe'
                    }
                }

                $attempts = [Math]::Min($MatchAt, 5)
                $totalReads = $attempts + 1
                $sleepCount = $attempts - 1
                Should -Invoke Invoke-PurviewRegisteredRoute -Times $totalReads -Exactly
                Should -Invoke Start-Sleep -Times $sleepCount -Exactly
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                    $Method -eq 'Post' -and
                    $Headers['Origin'] -ceq 'https://purview.microsoft.com' -and
                    ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-PolicyConfig'
                }
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }
        }
    }
}
