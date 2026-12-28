Describe 'Endpoint DLP mutation safety' {
    BeforeEach {
        $record = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @() }
        $fixture = @{ Response = [pscustomobject]@{ ResultData = @($record) } }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $fixture.Response }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            $fixture.Write = $Parameters
            $fixture.Response.ResultData = @([pscustomobject]$Parameters)
        }
        Mock Start-Sleep -ModuleName PurviewInternals { throw 'Expected immediate readback' }
    }

    It 'keeps the case-variant <Setting> sibling byte for byte' -ForEach @(
        @{ Setting = 'UnallowedApp'; Entity = 'Application' }
        @{ Setting = 'UnallowedBrowser'; Entity = 'Browser' }
    ) {
        $sibling = '{"Setting":"SETTING", "Value":"demo","Executable":"demo.exe","Extra":{"keep":1}}'.Replace('SETTING', $Setting)
        $record.EndpointDlpGlobalSettingsPsws = @(
            $sibling
            $sibling.Replace('"demo"', '"Demo"')
        )
        & "Get-PurviewEndpointDlpUnallowed$Entity" | Where-Object Name -CEQ 'Demo' |
            & "Remove-PurviewEndpointDlpUnallowed$Entity" -Confirm:$false
        $fixture.Write.EndpointDlpGlobalSettingsPsws | Should -HaveCount 1
        $fixture.Write.EndpointDlpGlobalSettingsPsws[0] | Should -BeExactly $sibling
    }

    Context 'disabled limit with a retained cap' {
        BeforeEach {
            $record.EndpointDlpGlobalSettingsPsws = @(
                '{"Setting":"AdvancedClassificationEnabled","Value":"true"}'
                '{"Setting":"BandwidthLimitEnabled","Value":"false"}'
                '{"Setting":"DailyBandwidthLimitInMB","Value":"1100"}'
            )
        }

        It 'round-trips 1100 MB without writing' {
            $saved = Get-PurviewEndpointDlpAdvancedClassificationSetting |
                Set-PurviewEndpointDlpAdvancedClassificationSetting -PassThru -Confirm:$false
            $saved.DailyBandwidthLimitInMb | Should -Be 1100
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
        }

        It 'clears the retained cap on explicit disable' {
            Set-PurviewEndpointDlpAdvancedClassificationSetting -BandwidthLimitEnabled $false -Confirm:$false
            ($fixture.Write.EndpointDlpGlobalSettingsPsws | ConvertFrom-Json | Where-Object Setting -eq DailyBandwidthLimitInMB).Value | Should -Be '0'
        }
    }

    It 'rejects <Failure> before any JIT mutation' -ForEach @(
        @{ Failure = 'failed status'; Payload = '{"ResultStatus":"Failed","ResultData":[]}' }
        @{ Failure = 'failed result code'; Payload = '{"ResultCode":403,"ResultData":[]}' }
        @{ Failure = 'error data'; Payload = '{"ErrorData":{"ErrorType":"Denied","ErrorMessage":""},"ResultData":[]}' }
        @{ Failure = 'invalid record'; Payload = '{"ResultData":[{}]}' }
        @{ Failure = 'OData error'; Payload = '{"error":{"code":"Denied"},"ResultData":[]}' }
        @{ Failure = 'record failure'; Payload = '{"ResultData":[{"ResultStatus":"Failed","Name":"Jit"}]}' }
        @{ Failure = 'multiple settings'; Payload = '{"ResultData":[{"Name":"One","Enabled":true},{"Name":"Two","Enabled":false}]}' }
        @{ Failure = 'missing result'; Payload = '{}' }
    ) {
        $fixture.Response = ConvertFrom-Json $Payload
        { Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -Confirm:$false } | Should -Throw '*unavailable*'
        { Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $false -Confirm:$false } | Should -Throw '*unavailable*'
        { Remove-PurviewEndpointDlpJustInTimeProtectionSetting -Confirm:$false } | Should -Throw '*unavailable*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
    }

    It 'allows JIT creation after a successful empty read' {
        $fixture.Response = [pscustomobject]@{
            ResultData = @()
            ErrorData = [pscustomobject]@{ ErrorType = ''; ErrorMessage = '' }
        }
        (Get-PurviewEndpointDlpJustInTimeProtectionSetting).Status | Should -Be 'NotConfigured'
        Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 1 -ParameterFilter { $CmdletName -eq 'New-JitConfiguration' }
    }

    It 'rejects a filtered application list but allows an explicit replacement' {
        $record | Add-Member DlpAppGroupsPsws @('{"Name":"Pilot","Apps":[{"Name":"A","ExecutableName":"a.exe"},{"Name":"B","ExecutableName":"b.exe"}]}')
        $partial = Get-PurviewEndpointDlpApplicationGroup -Name Pilot -ApplicationName A
        $partial.Applications.Name | Should -Be 'A'
        { $partial | Set-PurviewEndpointDlpApplicationGroup -Description Updated -Confirm:$false } | Should -Throw '*omit existing group members*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
        Set-PurviewEndpointDlpApplicationGroup -Name Pilot -Application $partial.Applications -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 1
    }

    It 'prevents a stale pipeline from recreating or replacing a group after deletion' {
        $group = '{"Id":"original","Name":"Pilot","Apps":[{"Name":"A","ExecutableName":"a.exe"}]}'
        $record | Add-Member DlpAppGroupsPsws @($group)
        $original = Get-PurviewEndpointDlpApplicationGroup -Name Pilot
        $record.DlpAppGroupsPsws = @()
        { $original | Set-PurviewEndpointDlpApplicationGroup -Description Updated -Confirm:$false } | Should -Throw '*no longer matches*'
        $record.DlpAppGroupsPsws = @($group.Replace('original','replacement'))
        { $original | Set-PurviewEndpointDlpApplicationGroup -Description Updated -Confirm:$false } | Should -Throw '*no longer matches*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
        $record.DlpAppGroupsPsws = @()
        Set-PurviewEndpointDlpApplicationGroup -Name Pilot -Application $original.Applications -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 1
    }

    It 'rejects stale piped membership even when the member count is unchanged' {
        $record | Add-Member DlpAppGroupsPsws @('{"Name":"Pilot","Apps":[{"Name":"A","ExecutableName":"a.exe"},{"Name":"B","ExecutableName":"b.exe"}]}')
        $original = Get-PurviewEndpointDlpApplicationGroup -Name Pilot
        $record.DlpAppGroupsPsws = @('{"Name":"Pilot","Apps":[{"Name":"A","ExecutableName":"a.exe"},{"Name":"C","ExecutableName":"c.exe"}]}')
        { $original | Set-PurviewEndpointDlpApplicationGroup -Description Updated -Confirm:$false } | Should -Throw '*explicitly*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
        Get-PurviewEndpointDlpApplicationGroup -Name Pilot | Set-PurviewEndpointDlpApplicationGroup -Description Updated -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 1
    }

    It 'runs the published printer and removable media previews' {
        Set-PurviewEndpointDlpPrinterGroup -Name 'Office printers' -Printer @{ Alias = 'Office'; FriendlyPrinterName = 'Office Laser' } -WhatIf
        Set-PurviewRemovableMediaGroup -Name 'Managed storage' -RemovableMedia @{ Alias = 'Finance USB'; SerialNumberId = 'USB-001' } -WhatIf
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly 2
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 0
    }

    It 'returns literal <Family> names after write, no-op and preview' -ForEach @(
        @{ Family = 'EndpointDlpApplication'; First = @{ Application = @{ Name = 'A'; ExecutableName = 'a.exe' } }; Change = @{ Application = @{ Name = 'B'; ExecutableName = 'b.exe' } } }
        @{ Family = 'EndpointDlpFileExtension'; First = @{ Extension = 'txt' }; Change = @{ Extension = 'csv' } }
        @{ Family = 'EndpointDlpPrinter'; First = @{ Printer = @{ Alias = 'Office'; FriendlyPrinterName = 'Laser' } }; Change = @{ Printer = @{ Alias = 'Other'; FriendlyPrinterName = 'Ink' } } }
        @{ Family = 'RemovableMedia'; First = @{ RemovableMedia = @{ Alias = 'USB'; SerialNumberId = '001' } }; Change = @{ RemovableMedia = @{ Alias = 'USB'; SerialNumberId = '002' } } }
    ) {
        $setter = "Set-Purview${Family}Group"
        & $setter -Name PilotX @First -Confirm:$false
        $written = & $setter -Name 'Pilot[X]' @First -PassThru -Confirm:$false
        $written.Name | Should -BeExactly 'Pilot[X]'
        $unchanged = & $setter -Name 'Pilot[X]' @First -PassThru -Confirm:$false
        $unchanged.Name | Should -BeExactly 'Pilot[X]'
        $preview = & $setter -Name 'Pilot[X]' @Change -PassThru -WhatIf
        $preview.Name | Should -BeExactly 'Pilot[X]'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly 2
    }
}
