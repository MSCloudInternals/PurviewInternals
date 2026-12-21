Describe 'Endpoint DLP PolicyConfig write confirmation' {
    It 'confirms <Command> with <Scenario>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $false; Scenario = 'an immediate match'; MatchAt = 1 }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'delayed persistence'; MatchAt = 3 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'delayed persistence on the last attempt'; MatchAt = 5 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'persistent stale readback'; MatchAt = 6 }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'empty envelope before an explicitly empty settings list'; MatchAt = 2; EmptyPswsReadback = $true; TransientResponse = '{"ResultData":[]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a null settings row before an explicitly empty settings list'; MatchAt = 2; EmptyPswsReadback = $true; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[null]}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'a stale exact native row on every attempt'; MatchAt = 6; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'a stale exact native row that disappears on the last attempt'; MatchAt = 5; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a stale exact native row on every attempt'; MatchAt = 6; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a stale exact native row that disappears on the last attempt'; MatchAt = 5; NativeReadback = $true }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'placeholder rows on every attempt'; MatchAt = 6; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[null,"",{}]}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a placeholder list before a valid read'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":"[{}]"}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'an empty PSWS list with an unsupported fallback'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[],"EndpointDlpGlobalSettings":{"Setting":"AuditFileActivity","Value":"true"}}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $true; Scenario = 'an incomplete app row alongside a valid setting'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AuditFileActivity","Value":"true"},{"Setting":"UnallowedApp","Value":"Test Editor"}]}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'a null row alongside a valid setting'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AuditFileActivity","Value":"true"},null]}]}' }
        @{ Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $true; Scenario = 'an explicitly empty JSON fallback'; MatchAt = 1; EmptyJsonFallback = $true }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'array-valued Value in readback'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedApp","Value":["Test Editor"],"Executable":"test-editor.exe"}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'array-valued Executable in readback'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedApp","Value":"Test Editor","Executable":["test-editor.exe"]}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'array-valued both fields in readback'; MatchAt = 6; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedApp","Value":["Test Editor"],"Executable":["test-editor.exe"]}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $false; Scenario = 'array-valued Value in readback'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedBrowser","Value":["Test Editor"],"Executable":"test-editor.exe"}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $false; Scenario = 'array-valued Executable in readback'; MatchAt = 2; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedBrowser","Value":"Test Editor","Executable":["test-editor.exe"]}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'; Remove = $false; Scenario = 'array-valued both fields in readback'; MatchAt = 6; TransientResponse = '{"ResultData":[{"EndpointDlpGlobalSettings":[{"Setting":"UnallowedBrowser","Value":["Test Editor"],"Executable":["test-editor.exe"]}]}]}' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'; Remove = $false; Scenario = 'a stale duplicate before the confirmed row'; MatchAt = 2; Duplicate = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Setting = $Setting; Remove = $Remove; MatchAt = $MatchAt; TransientResponse = $TransientResponse; EmptyPswsReadback = $EmptyPswsReadback; Duplicate = $Duplicate; EmptyJsonFallback = $EmptyJsonFallback; NativeReadback = $NativeReadback } {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $script:policyConfigPostSent = $false
                $script:policyConfigReadbacks = 0
                $script:policyConfigMatchAt = $MatchAt
                $script:policyConfigRemove = $Remove
                $script:policyConfigTransientResponse = $TransientResponse
                $script:policyConfigDuplicate = $Duplicate
                $script:policyConfigEmptyPswsReadback = $EmptyPswsReadback
                $script:policyConfigEmptyJsonFallback = $EmptyJsonFallback
                $script:policyConfigNativeReadback = $NativeReadback
                $script:policyConfigRow = @{
                    Setting = $Setting
                    Value = 'Test Editor'
                    Executable = 'test-editor.exe'
                    FfeEnabled = 'false'
                } | ConvertTo-Json -Compress

                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    if ($script:policyConfigPostSent) {
                        $script:policyConfigReadbacks++
                    }
                    $persisted = $script:policyConfigReadbacks -ge $script:policyConfigMatchAt
                    if ($script:policyConfigTransientResponse -and $script:policyConfigPostSent -and -not $persisted) {
                        return $script:policyConfigTransientResponse | ConvertFrom-Json
                    }
                    if ($persisted -and $script:policyConfigEmptyJsonFallback) {
                        return [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettings = '[]' }) }
                    }
                    $rows = @(
                        if (-not $script:policyConfigEmptyPswsReadback) {
                            '{"Setting":"AuditFileActivity","Value":"true"}'
                        }
                        if ($persisted -xor $script:policyConfigRemove) {
                            $script:policyConfigRow
                        }
                        if ($script:policyConfigPostSent -and $script:policyConfigDuplicate -and -not $persisted) {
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

Describe 'Endpoint DLP PolicyConfig write preflight' {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' } -ModuleName PurviewInternals
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals
    }

    It 'rejects <Scenario> before dispatch' -ForEach @(
        @{ Scenario = 'an empty ResultData envelope'; Response = '{"ResultData":[]}' }
        @{ Scenario = 'an empty value envelope'; Response = '{"value":[]}' }
        @{ Scenario = 'a null ResultData payload'; Response = '{"ResultData":null}' }
        @{ Scenario = 'a null entry'; Response = '{"value":[null]}' }
        @{ Scenario = 'a scalar entry'; Response = '{"ResultData":[42]}'; ExpectedMessage = 'Purview PolicyConfig returned a malformed settings record.' }
        @{ Scenario = 'an empty object entry'; Response = '{"value":[{}]}'; ExpectedMessage = 'Purview PolicyConfig returned an unrecognized settings record.' }
        @{ Scenario = 'a metadata-only entry'; Response = '{"ResultData":[{"@odata.context":"fixture"}]}'; ExpectedMessage = 'Purview PolicyConfig returned an unrecognized settings record.' }
    ) {
        $fixture = $Response | ConvertFrom-Json
        Mock Invoke-PurviewRegisteredRoute { $fixture }.GetNewClosure() -ModuleName PurviewInternals

        $failure = $null
        try {
            Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -TenantId 'tenant-test' -Confirm:$false
        }
        catch {
            $failure = $_
        }

        Should -Invoke Invoke-PurviewAdminApiCommand -Times 0 -Exactly -ModuleName PurviewInternals
        $failure.Exception.Message | Should -BeExactly ($ExpectedMessage ?? 'Purview PolicyConfig did not include a settings record.')
    }

    It 'rejects <Scenario> before dispatch' -ForEach @(
        @{ Scenario = 'null PSWS settings'; Response = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":null}]}' }
        @{ Scenario = 'a null PSWS row'; Response = '{"value":[{"EndpointDlpGlobalSettingsPsws":[null]}]}' }
        @{ Scenario = 'mixed valid and null PSWS rows'; Response = '{"EndpointDlpGlobalSettingsPsws":["{\"Setting\":\"NetworkShareCoverage\",\"Value\":\"true\"}",null]}' }
        @{ Scenario = 'mixed valid and malformed PSWS rows'; Response = '{"EndpointDlpGlobalSettingsPsws":["{\"Setting\":\"NetworkShareCoverage\",\"Value\":\"true\"}","not a settings row"]}' }
        @{ Scenario = 'a malformed legacy list'; Response = '{"EndpointDlpGlobalSettingsPsws":null,"EndpointDlpGlobalSettings":"[null]"}' }
        @{ Scenario = 'an object legacy field alongside explicit empty PSWS'; Response = '{"EndpointDlpGlobalSettingsPsws":[],"EndpointDlpGlobalSettings":{}}' }
        @{ Scenario = 'a site-only record'; Response = '{"ResultData":[{"SiteGroupsPsws":[]}]}' }
        @{ Scenario = 'a placeholder-only list'; Response = '{"EndpointDlpGlobalSettingsPsws":["{}"]}' }
    ) {
        $fixture = $Response | ConvertFrom-Json
        Mock Invoke-PurviewRegisteredRoute { $fixture }.GetNewClosure() -ModuleName PurviewInternals

        $failure = $null
        try {
            Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -TenantId 'tenant-test' -Confirm:$false
        }
        catch {
            $failure = $_
        }

        Should -Invoke Invoke-PurviewAdminApiCommand -Times 0 -Exactly -ModuleName PurviewInternals
        $failure.Exception.Message | Should -BeExactly 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
    }

    It 'rejects <Scenario> for the existing audit activity target' -ForEach @(
        @{ Scenario = 'a missing value'; Rows = '[{"Setting":"AuditFileActivity"}]' }
        @{ Scenario = 'a null value'; Rows = '[{"Setting":"AuditFileActivity","Value":null}]' }
        @{ Scenario = 'a non-Boolean string'; Rows = '[{"Setting":"AuditFileActivity","Value":"unknown"}]' }
        @{ Scenario = 'a numeric value'; Rows = '[{"Setting":"AuditFileActivity","Value":0}]' }
        @{ Scenario = 'an array value'; Rows = '[{"Setting":"AuditFileActivity","Value":[false]}]' }
        @{ Scenario = 'a malformed duplicate'; Rows = '[{"Setting":"AuditFileActivity","Value":false},{"Setting":"AuditFileActivity","Value":"unknown"}]' }
    ) {
        $fixture = ('{"EndpointDlpGlobalSettingsPsws":' + $Rows + '}') | ConvertFrom-Json
        Mock Invoke-PurviewRegisteredRoute { $fixture }.GetNewClosure() -ModuleName PurviewInternals

        $failure = $null
        try {
            Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -TenantId 'tenant-test' -Confirm:$false
        }
        catch {
            $failure = $_
        }

        Should -Invoke Invoke-PurviewAdminApiCommand -Times 0 -Exactly -ModuleName PurviewInternals
        $failure.Exception.Message | Should -BeExactly 'Purview PolicyConfig included an invalid Boolean value for AuditFileActivity.'
    }

    It 'reads <Scenario> without treating it as a writable baseline' -ForEach @(
        @{ Scenario = 'a site-only record'; Response = '{"ResultData":[{"SiteGroupsPsws":[]}]}' }
        @{ Scenario = 'a placeholder-only list'; Response = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":["{}"]}]}' }
    ) {
        $fixture = $Response | ConvertFrom-Json
        Mock Invoke-PurviewRegisteredRoute { $fixture }.GetNewClosure() -ModuleName PurviewInternals

        $result = Get-PurviewEndpointDlpSetting -TenantId 'tenant-test'

        $result.SettingCount | Should -Be 0
        $result.Raw | Should -Be $fixture.ResultData[0]
    }

    It 'preserves unrelated settings and a placeholder alongside a usable row' {
        Mock Invoke-PurviewRegisteredRoute {
            '{"EndpointDlpGlobalSettingsPsws":[{},{"Setting":"FixtureSetting","Value":{"nested":[1,null]}}]}' | ConvertFrom-Json
        } -ModuleName PurviewInternals

        Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -TenantId 'tenant-test' -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -Times 1 -Exactly -ModuleName PurviewInternals -ParameterFilter {
            $Parameters.EndpointDlpGlobalSettingsPsws -ccontains '{}' -and
            $Parameters.EndpointDlpGlobalSettingsPsws -ccontains '{"Setting":"FixtureSetting","Value":{"nested":[1,null]}}'
        }
    }

    It 'dispatches from <Scenario>' -ForEach @(
        @{ Scenario = 'a wrapped record with an explicit empty PSWS list'; Response = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Scenario = 'a bare record with an explicit empty PSWS list'; Response = '{"EndpointDlpGlobalSettingsPsws":[]}' }
        @{ Scenario = 'a value record with null PSWS and a legacy JSON list'; Response = '{"value":[{"EndpointDlpGlobalSettingsPsws":null,"EndpointDlpGlobalSettings":"[{\"Setting\":\"NetworkShareCoverage\",\"Value\":\"true\"}]"}]}'; Legacy = $true }
        @{ Scenario = 'a record with null PSWS and a native legacy array'; Response = '{"EndpointDlpGlobalSettingsPsws":null,"EndpointDlpGlobalSettings":[{"Setting":"NetworkShareCoverage","Value":"true"}]}'; Legacy = $true }
        @{ Scenario = 'a record with an explicitly empty legacy JSON list'; Response = '{"EndpointDlpGlobalSettingsPsws":null,"EndpointDlpGlobalSettings":"[]"}' }
        @{ Scenario = 'a native Boolean target'; Response = '{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AuditFileActivity","Value":false}]}' }
        @{ Scenario = 'a wrapped Boolean string target'; Response = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":["{\"Setting\":\"AuditFileActivity\",\"Value\":\"False\"}","{}"]}]}' }
    ) {
        $fixture = $Response | ConvertFrom-Json
        Mock Invoke-PurviewRegisteredRoute { $fixture }.GetNewClosure() -ModuleName PurviewInternals

        Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -TenantId 'tenant-test' -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -Times 1 -Exactly -ModuleName PurviewInternals -ParameterFilter {
            $CmdletName -eq 'Set-PolicyConfig' -and
            @($Parameters.EndpointDlpGlobalSettingsPsws | ConvertFrom-Json |
                Where-Object { $_.Setting -eq 'AuditFileActivity' -and $_.Value -eq 'true' }).Count -eq 1
        }
        if ($Legacy) {
            Should -Invoke Invoke-PurviewAdminApiCommand -Times 1 -Exactly -ModuleName PurviewInternals -ParameterFilter {
                @($Parameters.EndpointDlpGlobalSettingsPsws | ConvertFrom-Json |
                    Where-Object { $_.Setting -eq 'NetworkShareCoverage' -and $_.Value -eq 'true' }).Count -eq 1
            }
        }
    }
}
