Describe 'Endpoint DLP PolicyConfig safety' {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals -ParameterFilter { $Page -eq 'EndpointDlp' }
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest { throw 'Unexpected HTTP request.' } -ModuleName PurviewInternals
        $scenarioState = @{}
        $writes = [System.Collections.Generic.List[hashtable]]::new()
        $reads = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-PurviewAdminApiCommand { $writes.Add($Parameters) } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            $reads.Add($writes.Count)
            $record = $scenarioState.Baseline
            if ($writes.Count) {
                $record = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $writes[0].EndpointDlpGlobalSettingsPsws }
                if ($scenarioState.Transient -and ($reads.Count -eq 2 -or $scenarioState.RepeatTransient)) {
                    $record = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $scenarioState.Transient }
                }
            }
            [pscustomobject]@{ ResultData = @($record) }
        } -ModuleName PurviewInternals -ParameterFilter { $Name -eq 'GetDlpSetting' }
    }

    It 'rejects duplicate names before dispatch in <Command>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpUnallowedApplication' }
        @{ Command = 'Set-PurviewEndpointDlpUnallowedBrowser' }
    ) {
        $scenarioState.Baseline = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @() }

        { & $Command -Name 'Editor', 'editor' -Executable 'first.exe', 'second.exe' -Confirm:$false } |
            Should -Throw -ExpectedMessage '*Each -Name value must be unique*'
        $writes | Should -HaveCount 0
    }

    It 'retries readback when a surviving restriction <Scenario>' -ForEach @(
        @{ Scenario = 'flips FfeEnabled'; Property = 'FfeEnabled'; Value = $true }
        @{ Scenario = 'drops FfeEnabled'; Property = 'FfeEnabled'; Missing = $true }
        @{ Scenario = 'alters nested metadata'; Property = 'Metadata'; Value = @{ Values = @('second', 'first'); Enabled = $true } }
    ) {
        $toRemove = '{"Setting":"UnallowedBrowser","Value":"Target","Executable":"target.exe"}'
        $sibling = [ordered]@{
            Setting = 'UnallowedApp'
            Value = 'Editor'
            Executable = 'editor.exe'
            FfeEnabled = 'false'
            Metadata = [ordered]@{ Enabled = $true; Values = @('first', 'second') }
        }
        $scenarioState.Baseline = [pscustomobject]@{
            EndpointDlpGlobalSettingsPsws = @($toRemove, (ConvertTo-Json -InputObject $sibling -Depth 10 -Compress))
        }
        if ($Missing) {
            $sibling.Remove($Property)
        }
        else {
            $sibling[$Property] = $Value
        }
        $scenarioState.Transient = @(ConvertTo-Json -InputObject $sibling -Depth 10 -Compress)

        Remove-PurviewEndpointDlpUnallowedBrowser -Name 'Target' -Confirm:$false

        $writes | Should -HaveCount 1
        $reads | Should -HaveCount 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'sanitizes nested JSON failures in <Scenario> and error history' -ForEach @(
        @{ Scenario = 'the endpoint settings getter'; Expected = 'Failed to parse a Purview JSON value.' }
        @{ Scenario = 'the evidence getter'; Expected = 'Failed to parse a Purview JSON value.' }
        @{ Scenario = 'the evidence setter'; Expected = 'EvidenceStoreSettings contains invalid JSON in its Value.' }
        @{ Scenario = 'a failed bounded readback'; Expected = '*after 5 attempts*'; Readback = $true }
    ) {
        $badNested = '{"SyntheticNestedProperty":{"SYNTHETIC_NESTED_RESPONSE":!}}'
        $badRow = ConvertTo-Json -InputObject @{ Setting = 'EvidenceStoreSettings'; Value = $badNested } -Compress
        if ($Readback) {
            $scenarioState.Baseline = [pscustomobject]@{
                EndpointDlpGlobalSettingsPsws = @('{"Setting":"PathExclusion","Value":"C:\\Original"}')
            }
            $scenarioState.Transient = @(
                '{"Setting":"PathExclusion","Value":"C:\\Original"}'
                '{"Setting":"PathExclusion","Value":"C:\\New"}'
                $badRow
            )
            $scenarioState.RepeatTransient = $true
        }
        else {
            $scenarioState.Baseline = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($badRow) }
        }

        $failure = $null
        try {
            switch ($Scenario) {
                'the endpoint settings getter' { Get-PurviewEndpointDlpSetting }
                'the evidence getter' { Get-PurviewEndpointDlpEvidenceCollectionSetting }
                'the evidence setter' { Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -Confirm:$false }
                'a failed bounded readback' { Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\New' -Confirm:$false }
            }
        }
        catch {
            $failure = $_
        }

        $failure.Exception.Message | Should -BeLike $Expected
        $failure.Exception.InnerException | Should -BeNullOrEmpty
        ($global:Error | Out-String) | Should -Not -Match 'SyntheticNestedProperty|SYNTHETIC_NESTED_RESPONSE'
        if ($Readback) {
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewEndpointDlpWriteUnconfirmed*'
            $writes | Should -HaveCount 1
            $reads | Should -HaveCount 6
        }
        else {
            $writes | Should -HaveCount 0
        }
    }

    Context '<Format> baseline' -ForEach @(
        @{ Format = 'PSWS' }
        @{ Format = 'legacy JSON' }
    ) {
        It 'blocks dispatch when <Scenario>' -ForEach @(
            @{ Scenario = 'a Windows path is missing Value'; Invalid = '{"Setting":"PathExclusion"}' }
            @{ Scenario = 'a Mac path has a null Value'; Invalid = '{"Setting":"MacPathExclusion","Value":null}' }
            @{ Scenario = 'a Windows path has a numeric Value'; Invalid = '{"Setting":"PathExclusion","Value":7}' }
            @{ Scenario = 'a Mac path has an array Value'; Invalid = '{"Setting":"MacPathExclusion","Value":["/tmp/path"]}' }
            @{ Scenario = 'an app has no executable'; Invalid = '{"Setting":"UnallowedApp","Value":"Editor"}' }
            @{ Scenario = 'a browser has no name'; Invalid = '{"Setting":"UnallowedBrowser","Executable":"browser.exe"}' }
            @{ Scenario = 'an app has an array name'; Invalid = '{"Setting":"UnallowedApp","Value":["Editor"],"Executable":"editor.exe"}' }
            @{ Scenario = 'a browser has a blank executable'; Invalid = '{"Setting":"UnallowedBrowser","Value":"Browser","Executable":" "}' }
        ) {
            $rows = @('{"Setting":"AuditFileActivity","Value":"true"}', $Invalid)
            $scenarioState.Baseline = if ($Format -eq 'PSWS') {
                [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $rows }
            }
            else {
                [pscustomobject]@{ EndpointDlpGlobalSettings = '[' + ($rows -join ',') + ']' }
            }

            { Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/tmp/new' -Confirm:$false } |
                Should -Throw -ExpectedMessage '*readable endpoint DLP settings list*'
            { Set-PurviewEndpointDlpUnallowedApplication -Name 'New App' -Executable 'app.exe' -Confirm:$false } |
                Should -Throw -ExpectedMessage '*readable endpoint DLP settings list*'
            { Set-PurviewEndpointDlpUnallowedBrowser -Name 'New Browser' -Executable 'browser.exe' -Confirm:$false } |
                Should -Throw -ExpectedMessage '*readable endpoint DLP settings list*'
            $writes | Should -HaveCount 0
        }

        It 'sanitizes parser failures in the exception and error history' {
            $marker = 'SYNTHETIC_RESPONSE_MARKER'
            $property = 'SyntheticPropertyMarker'
            $invalid = '{"' + $property + '":{"' + $marker + '":!}}'
            $scenarioState.Baseline = if ($Format -eq 'PSWS') {
                [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($invalid) }
            }
            else {
                [pscustomobject]@{ EndpointDlpGlobalSettings = "[$invalid]" }
            }

            $failure = $null
            try {
                Get-PurviewEndpointDlpSetting
            }
            catch {
                $failure = $_
            }

            $failure.Exception.Message | Should -BeExactly 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            ($global:Error.Exception.Message -join "`n") | Should -Not -Match "$marker|$property"
        }
    }

    It 'preserves every untouched row in <Format> when running <Command>' -ForEach @(
        @{ Format = 'PSWS'; Command = 'Set-PurviewEndpointDlpPathExclusion'; Arguments = @{ Platform = 'Windows'; Path = @('C:\New', 'c:\new') } }
        @{ Format = 'legacy JSON'; Command = 'Remove-PurviewEndpointDlpPathExclusion'; Arguments = @{ Platform = 'Windows'; Path = 'C:\Target' } }
        @{ Format = 'PSWS'; Command = 'Set-PurviewEndpointDlpUnallowedApplication'; Arguments = @{ Name = 'Target'; Executable = 'new.exe' } }
        @{ Format = 'legacy JSON'; Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Arguments = @{ Name = 'Target' } }
        @{ Format = 'legacy JSON'; Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Arguments = @{ Name = 'Target'; Executable = 'new.exe' } }
        @{ Format = 'PSWS'; Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Arguments = @{ Name = 'Target' } }
    ) {
        $scenarioState.Transient = $null
        $untouched = @(
            '{"Setting":"PathExclusion", "Value":"C:\\Keep", "Extra":{"When":"2026-01-02T03:04:05.1200000Z"}}'
            '{"Setting":"PathExclusion","Value":"c:\\keep","Extra":"case variant"}'
            '{"Setting":"UnallowedApp","Value":"[123]","Executable":"sibling-app.exe","Extra":"keep"}'
            '{"Setting":"UnallowedBrowser","Value":"2026-01-02T03:04:05.1200000Z","Executable":"sibling-browser.exe"}'
            '{"Setting":"FixtureSetting","Value":"[123]"}'
            '{}'
        )
        $target = switch -Wildcard ($Command) {
            '*PathExclusion' { '{"Setting":"PathExclusion","Value":"C:\\Target"}' }
            '*Application' { '{"Setting":"UnallowedApp","Value":"Target","Executable":"old.exe"}' }
            '*Browser' { '{"Setting":"UnallowedBrowser","Value":"Target","Executable":"old.exe"}' }
        }
        $rows = $untouched + $target
        $scenarioState.Baseline = if ($Format -eq 'PSWS') {
            [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $rows }
        }
        else {
            [pscustomobject]@{ EndpointDlpGlobalSettings = '[' + ($rows -join ',') + ']' }
        }

        & $Command @Arguments -Confirm:$false
        $writes | Should -HaveCount 1
        $reads | Should -HaveCount 2
        $outgoing = $writes[0].EndpointDlpGlobalSettingsPsws
        for ($index = 0; $index -lt $untouched.Count; $index++) {
            $expected = $untouched[$index]
            if ($Format -eq 'legacy JSON') {
                $expected = ConvertFrom-Json -InputObject $expected -DateKind String | ConvertTo-Json -Depth 100 -Compress
            }
            $outgoing[$index] | Should -BeExactly $expected
        }
        if ($Command -eq 'Set-PurviewEndpointDlpPathExclusion') {
            $outgoing | Should -HaveCount ($rows.Count + 1)
            ($outgoing[-1] | ConvertFrom-Json).Value | Should -BeExactly 'C:\New'
        }
    }

    It 'retries when <Scenario>' -ForEach @(
        @{
            Scenario = 'an app still matches the name filter with a different executable'
            Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'
            Arguments = @{ Name = 'Target*' }; Stale = @{ Value = 'Target Renamed'; Executable = 'changed.exe' }
        }
        @{
            Scenario = 'a browser still matches the executable filter with a different name'
            Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'
            Arguments = @{ Executable = 'old*.exe' }; Stale = @{ Value = 'Different'; Executable = 'old-new.exe' }
        }
        @{
            Scenario = 'an app removal also drops a surviving sibling'
            Command = 'Remove-PurviewEndpointDlpUnallowedApplication'; Setting = 'UnallowedApp'
            Arguments = @{ Name = 'Target' }; OmitSibling = $true
        }
        @{
            Scenario = 'a browser update persists its target but drops a surviving sibling'
            Command = 'Set-PurviewEndpointDlpUnallowedBrowser'; Setting = 'UnallowedBrowser'
            Arguments = @{ Name = 'Target'; Executable = 'new.exe' }; OmitSibling = $true; UpdatedTarget = $true
        }
    ) {
        $unrelated = '{"Setting":"AuditFileActivity","Value":"true"}'
        $target = @{ Setting = $Setting; Value = 'Target'; Executable = 'old.exe' } | ConvertTo-Json -Compress
        $sibling = @{ Setting = $Setting; Value = 'Keep'; Executable = 'keep.exe' } | ConvertTo-Json -Compress
        $scenarioState.Baseline = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($unrelated, $target, $sibling) }
        $scenarioState.Transient = @(
            $unrelated
            if (-not $OmitSibling) { $sibling }
            if ($Stale) { ($Stale + @{ Setting = $Setting }) | ConvertTo-Json -Compress }
            if ($UpdatedTarget) { @{ Setting = $Setting; Value = 'Target'; Executable = 'new.exe' } | ConvertTo-Json -Compress }
        )

        $result = @(& $Command @Arguments -Confirm:$false -PassThru)
        $writes | Should -HaveCount 1
        $reads | Should -HaveCount 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
        $result.Name | Should -Contain 'Keep'
    }
}

Describe 'PolicyConfig writers preserve restrictions across the HTTP payload' {
    It 'round-trips PSWS rows through <Command>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpAuditFileActivitySetting'; Arguments = @{ Enabled = $true } }
        @{ Command = 'Set-PurviewRemovableMediaGroup'; Arguments = @{ Name = 'USB'; RemovableMedia = @([pscustomobject]@{ Alias = 'Drive'; SerialNumberId = 'fixture' }) } }
        @{ Command = 'Set-PurviewEndpointDlpPrinterGroup'; Arguments = @{ Name = 'Printers'; Printer = @([pscustomobject]@{ Alias = 'Lab'; FriendlyPrinterName = 'Fixture' }) } }
    ) {
        $rows = @(
            ' {"Setting":"UnallowedApp", "Value":"[123]", "Executable":"editor.exe"}'
            '{"Setting":"MacPathExclusion","Value":"","Extra":"untouched"}'
        )
        $wireRequests = [System.Collections.Generic.List[object]]::new()
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals -ParameterFilter { $Page -eq 'EndpointDlp' }
        Mock Get-PurviewPortalRequestHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            $settings = if ($wireRequests.Count) { $wireRequests[0].Parameters.EndpointDlpGlobalSettingsPsws } else { $rows }
            [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($settings) }) }
        } -ModuleName PurviewInternals -ParameterFilter { $Name -eq 'GetDlpSetting' }
        Mock Invoke-WebRequest { throw 'Unexpected HTTP request.' } -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            $wireRequests.Add((ConvertFrom-Json -InputObject $Body -DateKind String).CmdletInput)
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand' }

        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Arguments = $Arguments } {
            $previous = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                & $Command @Arguments -TenantId 'tenant-test' -Confirm:$false
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previous
            }
        }

        $wireRequests | Should -HaveCount 1
        $wireRequests[0].CmdletName | Should -BeExactly 'Set-PolicyConfig'
        $wire = $wireRequests[0].Parameters.EndpointDlpGlobalSettingsPsws
        $wire[0] | Should -BeExactly $rows[0]
        $wire[1] | Should -BeExactly $rows[1]
        $settings = Get-PurviewEndpointDlpSetting -TenantId 'tenant-test'
        $settings.UnallowedApps[0].Name | Should -BeExactly '[123]'
        $settings.SettingsByName['MacPathExclusion'][0].Raw.Value | Should -BeExactly ''
    }
}
