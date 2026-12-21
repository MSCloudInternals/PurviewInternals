Describe 'Endpoint DLP restriction updates through PolicyConfig' {
    It 'preserves untargeted rows for <Command> with <Scenario>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Executable = 'new.exe'; Scenario = 'a changed target' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Executable = 'new.exe'; Scenario = 'a changed target' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Executable = 'current.exe'; Scenario = 'an unchanged target' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Executable = 'current.exe'; Scenario = 'an unchanged target' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Executable = 'new.exe'; CaseVariant = $true; Scenario = 'a case variant of the targeted name' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Executable = 'new.exe'; CaseVariant = $true; Scenario = 'a case variant of the targeted name' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Setting = $Setting; Executable = $Executable; CaseVariant = $CaseVariant } {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $script:restrictionRows = @(
                    ('{{"Setting":"{0}","Value":"Sibling","Executable":"first.exe","FfeEnabled":"true","Metadata":{{"Id":1}}}}' -f $Setting)
                    '{"Setting":"AuditFileActivity","Value":"true"}'
                    ('{{"Value":"Target","Executable":"current.exe","Setting":"{0}"}}' -f $Setting)
                    ('{{"Setting":"{0}","Value":"sibling","Executable":"second.exe","FfeEnabled":"false","Metadata":{{"Id":2}}}}' -f $Setting)
                    if ($CaseVariant) {
                        ('{{"Setting":"{0}","Value":"target","Executable":"stale.exe"}}' -f $Setting)
                    }
                )
                $script:restrictionDispatch = $null

                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            EndpointDlpGlobalSettingsPsws = $script:restrictionDispatch.Parameters.EndpointDlpGlobalSettingsPsws ?? $script:restrictionRows
                            WhenChangedUTC = '2026-01-02T03:04:05.1200000Z'
                        })
                    }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
                Mock Invoke-WebRequest {
                    $script:restrictionDispatch = ($Body | ConvertFrom-Json -DateKind String).CmdletInput
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
                }

                $result = @(& $Command -Name Target -Executable $Executable -TenantId tenant-test -Confirm:$false -PassThru)

                if ($Executable -eq 'current.exe' -and -not $CaseVariant) {
                    Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                }
                else {
                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                        $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand'
                    }
                    $script:restrictionDispatch.CmdletName | Should -BeExactly 'Set-PolicyConfig'
                    $script:restrictionDispatch.Parameters.ConcurrencyToken | Should -BeExactly '2026-01-02T03:04:05.1200000Z'
                    $rows = $script:restrictionDispatch.Parameters.EndpointDlpGlobalSettingsPsws
                    $rows | Should -HaveCount $script:restrictionRows.Count
                    $rows[0] | Should -BeExactly $script:restrictionRows[0]
                    $rows[1] | Should -BeExactly $script:restrictionRows[1]
                    $rows[3] | Should -BeExactly $script:restrictionRows[3]
                    if ($CaseVariant) {
                        $rows[4] | Should -BeExactly $script:restrictionRows[4]
                    }
                    $updated = $rows[2] | ConvertFrom-Json
                    $updated.Setting | Should -BeExactly $Setting
                    $updated.Value | Should -BeExactly 'Target'
                    $updated.Executable | Should -BeExactly $Executable
                }

                $expectedExecutables = @('first.exe', $Executable, 'second.exe')
                if ($CaseVariant) { $expectedExecutables += 'stale.exe' }
                $result | Should -HaveCount $expectedExecutables.Count
                @($result.Executable) | Should -Be $expectedExecutables
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
                Remove-Variable restrictionRows, restrictionDispatch -Scope Script
            }
        }
    }
}
