[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'createsAndUpdates', Justification = 'Pester consumes the discovery variable as data for several It blocks.')]
param()

Describe 'DLP compliance policy and rule commands' {
    BeforeDiscovery {
        $operations = @(
            @{
                Verb = 'New'; Kind = 'Policy'
                Options = @{ Name = 'Devices Pilot'; EndpointDlpLocation = @('All'); ExchangeLocationException = @('Excluded'); Priority = 0 }
                Expected = @{ Name = 'Devices Pilot'; Mode = 'Enable'; EndpointDlpLocation = @('All'); ExchangeLocationException = @('Excluded'); Priority = 0 }
            }
            @{
                Verb = 'Set'; Kind = 'Policy'
                Options = @{ Name = 'Devices Pilot'; Mode = 'TestWithNotifications'; AddEndpointDlpLocation = @('All'); RemoveExchangeLocation = @('Excluded'); Comment = '' }
                Expected = @{ Identity = 'Devices Pilot'; Mode = 'TestWithNotifications'; AddEndpointDlpLocation = @('All'); RemoveExchangeLocation = @('Excluded'); Comment = '' }
            }
            @{
                Verb = 'Remove'; Kind = 'Policy'
                Options = @{ PolicyId = 'Devices Pilot' }
                Expected = @{ Identity = 'Devices Pilot' }
            }
            @{
                Verb = 'New'; Kind = 'Rule'
                Options = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot'; AdvancedRule = @(@{ Condition = 'synthetic' }); Disabled = $false }
                Expected = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot'; AdvancedRule = '[{"Condition":"synthetic"}]'; Disabled = $false }
            }
            @{
                Verb = 'Set'; Kind = 'Rule'
                Options = @{ RuleId = 'Pilot Rule'; AdvancedRule = ' { "Condition": "synthetic" } '; BlockAccess = $true; ReportSeverityLevel = 'Low' }
                Expected = @{ Identity = 'Pilot Rule'; AdvancedRule = ' { "Condition": "synthetic" } '; BlockAccess = $true; ReportSeverityLevel = 'Low' }
            }
            @{
                Verb = 'Remove'; Kind = 'Rule'
                Options = @{ Guid = 'Pilot Rule' }
                Expected = @{ Identity = 'Pilot Rule' }
            }
        )
        $createsAndUpdates = $operations | Where-Object Verb -ne Remove
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:dlpTestConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-default-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest { throw 'Unexpected offline web request.' } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:dlpTestConnection.Session
            $script:purviewPortalConnection = $script:dlpTestConnection.Connection
            $script:purviewPortalHeaders = $script:dlpTestConnection.Headers
            $script:purviewDisconnectEpoch = $script:dlpTestConnection.Epoch
            $script:purviewConnectionRevision = $script:dlpTestConnection.Revision
            Remove-Variable dlpTestConnection -Scope Script
        }
    }

    It '<Verb> <Kind> skips empty GUIDs before the resource ID' -ForEach @($operations | Where-Object Verb -ne New) {
        Mock Invoke-PurviewAdminApiCommand { @{ value = @() } } -ModuleName PurviewInternals
        $record = @{ Identity = [guid]::Empty; Guid = [guid]::Empty.ToString('B'); Name = 'Other' }
        $record["${Kind}Id"] = 'resource-id'
        $arguments = @{ InputObject = $record; Confirm = $false }
        if ($Verb -eq 'Set') { $arguments.Priority = 0 }

        & "$Verb-PurviewDlpCompliance$Kind" @arguments

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.Identity -eq 'resource-id'
        }
    }

    It '<Verb> <Kind> stops on an OData row error before readback' -ForEach $operations {
        Mock Invoke-PurviewAdminApiCommand {
            @{ value = @(@{ ResultStatus = 'Success' }, @{ error = @{ code = 'Denied'; message = 'private-detail' } }) }
        } -ModuleName PurviewInternals
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') { $arguments.PassThru = $true }

        { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
            Should -Throw "Purview reported that $Verb-DlpCompliance$Kind failed."
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'stops on an OData error beside a matching readback row' {
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') {
                return @{ value = @(@{ Name = 'Shared' }, @{ error = @{ message = 'private-detail' } }) }
            }
            @{ value = @() }
        } -ModuleName PurviewInternals

        { Set-PurviewDlpComplianceRule -Identity Shared -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw 'Set-DlpComplianceRule completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects same-name rule readbacks with <Scenario> on every attempt' -ForEach @(
        @{ Scenario = 'another parent'; Row = @{ Name = 'Shared'; RuleId = 'r1'; PolicyId = 'p2' } }
        @{ Scenario = 'another rule'; Row = @{ Name = 'Shared'; RuleId = 'r2'; PolicyId = 'p1' } }
        @{ Scenario = 'no rule ID'; Row = @{ Name = 'Shared'; PolicyId = 'p1' } }
        @{ Scenario = 'no parent ID'; Row = @{ Name = 'Shared'; RuleId = 'r1' } }
        @{ Scenario = 'no identifiers'; Row = @{ Name = 'Shared' } }
    ) {
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') { return @{ value = @($Row) } }
            @{ value = @() }
        } -ModuleName PurviewInternals
        $rule = @{ Identity = 'Shared'; RuleId = 'r1'; PolicyId = 'p1' }
        { Set-PurviewDlpComplianceRule -InputObject $rule -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw '*PassThru could not confirm a unique record.'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 3 -Exactly -ParameterFilter {
            $CmdletName -eq 'Get-DlpComplianceRule'
        }
    }

    It 'accepts an omitted policy name only when the assigned parent ID matches' {
        $policyId = '11111111-1111-1111-1111-111111111111'
        $rule = @{ RuleId = 'r1'; PolicyId = $policyId; PolicyName = 'Pilot' }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @(@{ RuleId = 'r1'; Policy = $policyId }) } }
            @{ value = @() }
        }
        (Set-PurviewDlpComplianceRule -InputObject $rule -Priority 0 -PassThru -Confirm:$false).RuleId | Should -Be 'r1'
        & (Get-Module PurviewInternals) {
            param($inputRule)
            Test-PurviewDlpInputRulePolicy -InputRule $inputRule -Rule @{ Policy = $inputRule.PolicyId; PolicyName = 'Other' }
            Test-PurviewDlpInputRulePolicy -InputRule $inputRule -Rule @{ PolicyName = 'Pilot' }
        } $rule | Should -Be @($false, $false)
    }

    It 'retries until both input identifiers agree for each rule in an envelope' {
        $rows = [Collections.Generic.Queue[object]]::new()
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r1'; ParentPolicyId = 'p2' })
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r1'; ParentPolicyId = 'p1' })
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r2'; ParentPolicyId = 'p2' })
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') { return @{ value = @($rows.Dequeue()) } }
            @{ value = @() }
        } -ModuleName PurviewInternals
        $envelope = @{ ResultData = @(
            @{ Identity = 'Shared'; RuleId = 'r1'; PolicyId = 'p1' }
            @{ Identity = 'Shared'; RuleId = 'r2'; PolicyId = 'p2' }
        ) }
        $result = Set-PurviewDlpComplianceRule -InputObject $envelope -Priority 0 -PassThru -Confirm:$false
        $result.ParentPolicyId | Should -Be @('p1', 'p2')
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It '<Verb> policy/rule <Kind> sends the Admin API command and bound parameters' -ForEach $operations {
        $arguments = $Options.Clone()
        $expectedParameters = $Expected.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.AdditionalParameters = @{ AdvancedOption = @('extra'); AnotherOption = $false }
            $expectedParameters.AdvancedOption = @('extra')
            $expectedParameters.AnotherOption = $false
        }
        $expectedCmdlet = "$Verb-DlpCompliance$Kind"
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        & "$Verb-PurviewDlpCompliance$Kind" @arguments -TenantId 'synthetic-override' -Confirm:$false -Verbose:$false |
            Should -BeNullOrEmpty

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $inputCommand.CmdletName | Should -BeExactly $expectedCmdlet
            $inputCommand.Parameters.Count | Should -Be $expectedParameters.Count
            foreach ($key in $expectedParameters.Keys) {
                $inputCommand.Parameters.Contains($key) | Should -BeTrue
                if ($expectedParameters[$key] -is [array]) {
                    ($inputCommand.Parameters[$key] -is [array]) | Should -BeTrue
                }
                $inputCommand.Parameters[$key] | Should -Be $expectedParameters[$key]
            }
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/synthetic-override/InvokeCommand' -and
                $Method -eq 'Post' -and $Headers['x-tid'] -eq 'synthetic-override' -and
                $Headers['x-servicetype'] -eq 'Ucc' -and $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
                $Headers['x-clientpage'] -eq 'datalosspreventionpolicies@mip' -and
                $Headers['Referer'] -eq 'https://purview.microsoft.com/datalossprevention/policies'
        }
    }

    It '<Verb> <Kind> makes zero requests and emits no objects on WhatIf' -ForEach $operations {
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        @(& "$Verb-PurviewDlpCompliance$Kind" @arguments -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        Should -Invoke Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Verb> <Kind> reads back the approved change with PassThru' -ForEach $createsAndUpdates {
        $expectedRead = "Get-DlpCompliance$Kind"
        $readbackParameters = if ($Verb -eq 'New' -and $Kind -eq 'Rule') {
            @{ Policy = $Expected.Policy }
        }
        else {
            @{ Identity = $Expected.Identity ?? $Expected.Name }
        }
        Mock Invoke-WebRequest {
            $cmdlet = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName
            $payload = switch ($cmdlet) {
                'Get-DlpCompliancePolicy' { '{"value":[{"Name":"Devices Pilot","Revision":"readback"}]}' }
                'Get-DlpComplianceRule' {
                    if ((ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Policy) {
                        '{"value":[{"Name":"Other Rule"},{"Name":"Pilot Rule","Revision":"readback"}]}'
                    }
                    else {
                        '{"value":[{"Name":"Pilot Rule","Revision":"readback"}]}'
                    }
                }
                default { '{"value":[{"Name":"write response"}]}' }
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
        } -ModuleName PurviewInternals

        $records = @(& "$Verb-PurviewDlpCompliance$Kind" @Options -PassThru -Confirm:$false)

        $records.Count | Should -Be 1
        $records[0].Revision | Should -Be 'readback'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            if ($inputCommand.CmdletName -ne $expectedRead) { return $false }
            foreach ($key in $readbackParameters.Keys) {
                $inputCommand.Parameters[$key] | Should -Be $readbackParameters[$key]
            }
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/synthetic-default-tenant/InvokeCommand'
        }
    }

    It '<Verb> <Kind> rejects blank or reserved AdditionalParameters keys' -ForEach $createsAndUpdates {
        foreach ($key in @('', ' ', 'pRiOrItY', 'TenantId', 'Confirm', 'Name')) {
            $arguments = $Options.Clone()
            $arguments.AdditionalParameters = @{ $key = 'invalid' }
            { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
                Should -Throw '*AdditionalParameters*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects an update without changes for <Kind>' -ForEach @(@{ Kind = 'Policy' }, @{ Kind = 'Rule' }) {
        { & "Set-PurviewDlpCompliance$Kind" -Identity 'synthetic' -AdditionalParameters @{} -Confirm:$false } |
            Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'allows an update using only additional parameters' {
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdditionalParameters @{ AdvancedOption = $false } -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-DlpComplianceRule' -and $Parameters.ContainsKey('AdvancedOption') -and
                $Parameters.AdvancedOption -eq $false
        }
    }

    It 'serializes an AdvancedRule <Shape> as a JSON object' -ForEach @(
        @{ Shape = 'hashtable'; AdvancedRule = @{ Condition = 'synthetic' } }
        @{ Shape = 'custom object'; AdvancedRule = [pscustomobject]@{ Condition = 'synthetic' } }
    ) {
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdvancedRule $AdvancedRule -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.AdvancedRule -ceq '{"Condition":"synthetic"}'
        }
    }

    It 'forwards JSON text returned by <Source> without encoding it again' -ForEach @(
        @{ Source = 'a literal' }
        @{ Source = 'Get-Content -Raw' }
        @{ Source = 'ConvertTo-Json' }
        @{ Source = 'Write-Output' }
    ) {
        $json = '{"Condition":"synthetic"}'
        $value = switch ($Source) {
            'Get-Content -Raw' {
                $jsonFile = Join-Path $TestDrive 'advanced-rule.json'
                Set-Content -LiteralPath $jsonFile -Value $json -NoNewline
                Get-Content -LiteralPath $jsonFile -Raw
            }
            'ConvertTo-Json' { ConvertTo-Json -InputObject @{ Condition = 'synthetic' } -Compress }
            'Write-Output' { Write-Output $json }
            default { $json }
        }
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdvancedRule $value -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.AdvancedRule -ceq $json
        }
    }

    It 'rejects <Description> AdvancedRule before dispatch' -ForEach @(
        @{ Description = 'malformed'; RuleValue = '{' }
        @{ Description = 'empty'; RuleValue = '' }
        @{ Description = 'whitespace'; RuleValue = ' ' }
        @{ Description = 'null'; RuleValue = $null }
    ) {
        { New-PurviewDlpComplianceRule -Name 'Pilot Rule' -Policy 'Devices Pilot' -AdvancedRule $RuleValue -Confirm:$false } |
            Should -Throw '*AdvancedRule*JSON*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects a deeply nested <Parameter> before dispatch' -ForEach @(
        @{ Parameter = 'AdvancedRule' }
        @{ Parameter = 'AdditionalParameters' }
    ) {
        $nested = 'leaf'
        for ($level = 0; $level -lt 24; $level++) {
            $nested = @{ Nested = $nested }
        }
        $options = if ($Parameter -eq 'AdvancedRule') {
            @{ AdvancedRule = $nested }
        }
        else {
            @{ AdditionalParameters = @{ SyntheticOption = $nested } }
        }

        { New-PurviewDlpComplianceRule -Name 'Pilot Rule' -Policy 'Devices Pilot' @options -Confirm:$false } |
            Should -Throw '*exceeds the JSON depth limit*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects additional-parameter Identity for a new <Kind>' -ForEach @(
        @{ Kind = 'Policy'; Options = @{ Name = 'Devices Pilot' } }
        @{ Kind = 'Rule'; Options = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot' } }
    ) {
        { & "New-PurviewDlpCompliance$Kind" @Options -AdditionalParameters @{ Identity = 'Other' } -PassThru -Confirm:$false } |
            Should -Throw '*reserved parameter name*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Verb> <Kind> rejects a <Scenario> PassThru result after a completed write' -ForEach @(
        @{ Verb = 'New'; Kind = 'Policy'; Scenario = 'missing'; Options = @{ Name = 'Target' }; Value = '[]' }
        @{ Verb = 'Set'; Kind = 'Policy'; Scenario = 'unrelated'; Options = @{ Identity = 'Target'; Priority = 0 }; Value = '[{"Name":"Other"}]' }
        @{ Verb = 'New'; Kind = 'Rule'; Scenario = 'DisplayName-only'; Options = @{ Name = 'Target'; Policy = 'Pilot' }; Value = '[{"Name":"Other","DisplayName":"Target"}]' }
        @{ Verb = 'Set'; Kind = 'Rule'; Scenario = 'duplicate'; Options = @{ Identity = 'Target'; Priority = 0 }; Value = '[{"Name":"Target"},{"Name":"target"}]' }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                '{"value":' + $Value + '}'
            }
            else {
                '{"value":[{"Name":"Target"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        { & "$Verb-PurviewDlpCompliance$Kind" @Options -PassThru -Confirm:$false } |
            Should -Throw "$Verb-DlpCompliance$Kind completed, but PassThru could not confirm a unique record."
        $expectedRequests = if ($Scenario -eq 'duplicate') { 2 } else { 4 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times $expectedRequests -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times ($expectedRequests - 2) -Exactly
    }

    It 'rejects a PassThru readback with <Scenario>' -ForEach @(
        @{
            Scenario = 'a policy ID presented as the rule identity'; Command = 'Set-PurviewDlpComplianceRule'
            Options = @{ Identity = 'a0000000-0000-0000-0000-000000000001'; Priority = 0 }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Other","RuleId":"r2","PolicyId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'a rule ID presented as the policy identity'; Command = 'Set-PurviewDlpCompliancePolicy'
            Options = @{ Identity = 'a0000000-0000-0000-0000-000000000001'; Priority = 0 }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Other","PolicyId":"p2","RuleId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'a same-name rule from another policy'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'a0000000-0000-0000-0000-000000000001' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyId":"a0000000-0000-0000-0000-000000000002"}]}'
        }
        @{
            Scenario = 'a rule ID that conflicts with the write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'a0000000-0000-0000-0000-000000000001' }
            WriteResult = '{"value":[{"Name":"Wanted","RuleId":"r1"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","RuleId":"r2","PolicyId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'an assigned ImmutableId that conflicts with the write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[{"Name":"Wanted","Guid":"42a6e5d0-a031-4fe5-b241-1371bf84dbb6","ImmutableId":"11111111-1111-1111-1111-111111111111"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","Guid":"42a6e5d0-a031-4fe5-b241-1371bf84dbb6","ImmutableId":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a policy ID that conflicts with the rule write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyId":"11111111-1111-1111-1111-111111111111"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyName":"Pilot","PolicyId":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a mismatched PolicyGuid'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = '11111111-1111-1111-1111-111111111111' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyGuid":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a mismatched PolicyName'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyName":"Different"}]}'
        }
        @{
            Scenario = 'a policy ID that conflicts with the write result'; Command = 'New-PurviewDlpCompliancePolicy'
            Options = @{ Name = 'Wanted' }
            WriteResult = '{"PolicyId":"p1"}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyId":"p2"}]}'
        }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                $ReadResult
            }
            else {
                $WriteResult
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        { & $Command @Options -PassThru -Confirm:$false } |
            Should -Throw '*completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'prefers the stable write ID and verifies the owning policy under <Scenario>' -ForEach @(
        @{ Scenario = 'a policy GUID'; OwningPolicy = 'a0000000-0000-0000-0000-000000000001' }
        @{ Scenario = 'a policy name'; OwningPolicy = 'Pilot' }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                '{"value":[{"Name":"Canonical name","RuleId":"r1","ParentPolicyName":"Pilot","ParentPolicyId":"a0000000-0000-0000-0000-000000000001"},{"Name":"Wanted","RuleId":"r2"},{"Name":"Wanted"}]}'
            }
            else {
                '{"value":[{"Name":"Wanted","RuleId":"R1"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        (New-PurviewDlpComplianceRule -Name 'Wanted' -Policy $OwningPolicy -PassThru -Confirm:$false).RuleId |
            Should -BeExactly 'r1'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'reads back a created rule with placeholder identifiers in the <PlaceholderResponse> response' -ForEach @(
        @{
            PlaceholderResponse = 'write'
            WriteImmutableId = '00000000-0000-0000-0000-000000000000'
            ReadImmutableId = 'ae8e6384-5137-4d55-a497-5d7bb65f64d7'
            WritePolicyId = '00000000-0000-0000-0000-000000000000'
            ReadPolicyId = '11111111-1111-1111-1111-111111111111'
        }
        @{
            PlaceholderResponse = 'readback'
            WriteImmutableId = 'ae8e6384-5137-4d55-a497-5d7bb65f64d7'
            ReadImmutableId = '{00000000-0000-0000-0000-000000000000}'
            WritePolicyId = '11111111-1111-1111-1111-111111111111'
            ReadPolicyId = '{00000000-0000-0000-0000-000000000000}'
        }
    ) {
        $expectedId = '42a6e5d0-a031-4fe5-b241-1371bf84dbb6'
        Mock Invoke-WebRequest {
            $isReadback = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpComplianceRule'
            $record = @{
                Name = 'Wanted'
                Guid = $expectedId
                ExchangeObjectId = $expectedId
                ImmutableId = if ($isReadback) { $ReadImmutableId } else { $WriteImmutableId }
                PolicyId = if ($isReadback) { $ReadPolicyId } else { $WritePolicyId }
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Compress
            }
        } -ModuleName PurviewInternals

        $rule = New-PurviewDlpComplianceRule -Name 'Wanted' -Policy '11111111-1111-1111-1111-111111111111' -PassThru -Confirm:$false

        $rule.Guid | Should -BeExactly $expectedId
        $rule.ExchangeObjectId | Should -BeExactly $expectedId
        $rule.ImmutableId | Should -BeExactly $ReadImmutableId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'recognizes a nested <Field> rejection without disclosing service data' -ForEach @(
        @{ Field = 'ResultStatus'; Record = '{"ResultStatus":"Failed","Message":"synthetic-private"}' }
        @{ Field = 'ErrorMessage'; Record = '{"ErrorMessage":"synthetic-private"}' }
        @{ Field = 'ErrorData'; Record = '{"ErrorData":{"ErrorMessage":"synthetic-private"}}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Record = $Record } {
            param($Record)
            $response = ConvertFrom-Json ('{"value":[{"ResultStatus":"Success"},' + $Record + ']}')
            Get-PurviewAdminApiErrorMessage -Response $response |
                Should -BeExactly 'Purview reported an error in an Admin API result.'
        }

        Mock Invoke-WebRequest {
            $readContent = '{"value":[{"Name":"Wanted"},' + $Record + ']}'
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readContent }
        } -ModuleName PurviewInternals
        { New-PurviewDlpCompliancePolicy -Name 'Wanted' -PassThru -Confirm:$false } |
            Should -Throw 'Purview reported that New-DlpCompliancePolicy failed.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'accepts nested success records with empty error fields' {
        InModuleScope PurviewInternals {
            $response = ConvertFrom-Json '{"value":[{"ResultStatus":"Success","ErrorMessage":" ","ErrorData":{}},{"ErrorData":[]}]}'
            Get-PurviewAdminApiErrorMessage -Response $response | Should -BeNullOrEmpty
        }
    }

    It 'rejects an Admin API text response containing a JSON error' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'text/plain' }
                Content = '  {"error":{"message":"synthetic-private-service-data"}}'
            }
        } -ModuleName PurviewInternals

        $failure = { Remove-PurviewDlpComplianceRule -Identity 'Wanted' -Confirm:$false } |
            Should -Throw -PassThru
        $failure.Exception.Message | Should -BeExactly 'Purview reported that Remove-DlpComplianceRule failed.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'filters a bare <Kind> JSON array with ordinal identity comparisons' -ForEach @(
        @{ Kind = 'Policy'; AdditionalFilter = @{} }
        @{ Kind = 'Rule'; AdditionalFilter = @{ Policy = '7' } }
    ) {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"Name":"Target","Id":1,"PolicyId":7},{"Name":"Other","Id":2,"PolicyId":8}]'
            }
        } -ModuleName PurviewInternals

        (& "Get-PurviewDlpCompliance$Kind" @AdditionalFilter -Identity '1').Name | Should -Be 'Target'
        & "Get-PurviewDlpCompliance$Kind" @AdditionalFilter -Identity '01' | Should -BeNullOrEmpty
        if ($Kind -eq 'Rule') {
            Get-PurviewDlpComplianceRule -Policy '07' | Should -BeNullOrEmpty
        }
    }

    It '<Verb> <Kind> surfaces Admin API rejection without exposing response details' -ForEach $operations {
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        foreach ($payload in @(
            '{"ErrorData":{"ErrorMessage":"private detail"}}',
            '{"error":{"message":"private detail"}}',
            '{"error":{"code":"private detail"}}',
            '{"ResultStatus":"Failure"}'
        )) {
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
            } -ModuleName PurviewInternals

            { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
                Should -Throw -ExpectedMessage "Purview reported that $Verb-DlpCompliance$Kind failed."
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'blocks dispatch after a <Change> during Admin API request preparation' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'revision change'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Get-PurviewPortalRequestHeader {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
            @{}
        } -ModuleName PurviewInternals

        { Remove-PurviewDlpComplianceRule -Identity 'Pilot Rule' -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'blocks readback after a <Change> during mutation dispatch' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'revision change'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        { New-PurviewDlpCompliancePolicy -Name 'Devices Pilot' -PassThru -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'returns the verified rule when the first readback has <Scenario>' -ForEach @(
        @{ Scenario = 'no records'; FirstStatus = 200 }
        @{ Scenario = 'a transient HTTP 503'; FirstStatus = 503 }
    ) {
        $readbackResponses = [Collections.Generic.Queue[hashtable]]::new()
        $readbackResponses.Enqueue(@{ StatusCode = $FirstStatus; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' })
        $readbackResponses.Enqueue(@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyName":"Pilot"}]}' })
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpComplianceRule') {
                return $readbackResponses.Dequeue()
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Wanted","RuleId":"r1"}]}' }
        } -ModuleName PurviewInternals

        (New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false).RuleId |
            Should -BeExactly 'r1'

        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter { $Milliseconds -eq 1500 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'New-DlpComplianceRule'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $commandInput = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $commandInput.CmdletName -eq 'Get-DlpComplianceRule' -and $commandInput.Parameters.Policy -eq 'Pilot'
        }
    }

    It 'does not retry readback after HTTP 403' {
        Mock Invoke-WebRequest {
            $statusCode = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') { 403 } else { 200 }
            @{ StatusCode = $statusCode; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        { New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false } |
            Should -Throw '*completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'stops retrying readback if the connection changes during the delay (<Change>)' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'replacement'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
        } -ModuleName PurviewInternals

        { New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'discards readback results when the active connection changes during readback' {
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpCompliancePolicy') {
                & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Devices Pilot"}]}' }
        } -ModuleName PurviewInternals

        { Set-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw -ErrorId 'PurviewPortalConnectionChanged*' -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'filters DI policy and rule records and sends the decoded XSRF header' {
        Mock Invoke-WebRequest {
            $payload = if ($Uri -match 'DlpCompliancePolicy') {
                '{"ResultData":[{"Name":"Devices Pilot","Guid":"policy-id"},{"Name":"Other"}]}'
            }
            else {
                '{"ResultData":[{"Name":"Pilot Rule","PolicyId":"policy-id"},{"Name":"Pilot Rule","PolicyId":"other-id"},{"Name":"Other Rule","PolicyId":"policy-id"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
        } -ModuleName PurviewInternals

        @(Get-PurviewDlpCompliancePolicy).Count | Should -Be 2
        (Get-PurviewDlpCompliancePolicy -Name 'devices pilot').Guid | Should -Be 'policy-id'
        (Get-PurviewDlpCompliancePolicy -Summary -Identity 'policy-id').Name | Should -Be 'Devices Pilot'
        Get-PurviewDlpCompliancePolicy -Identity 'missing' | Should -BeNullOrEmpty
        @(Get-PurviewDlpComplianceRule).Count | Should -Be 3
        @(Get-PurviewDlpComplianceRule -Policy 'policy-id').Count | Should -Be 2
        $rules = @(Get-PurviewDlpComplianceRule -Policy 'policy-id' -Identity 'Pilot Rule')
        $rules.Count | Should -Be 1
        $rules[0].PolicyId | Should -Be 'policy-id'
        Get-PurviewDlpComplianceRule -Identity 'missing' | Should -BeNullOrEmpty

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 8 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -like 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliance*' -and
                $Headers['x-xsrf-token'] -ceq 'fake:token'
        }
    }
}

Describe 'DataInsights DLP getter filter validation' {
    It 'rejects Raw with <Filter> on <Getter> before dispatch' -ForEach @(
        @{ Getter = 'Get-PurviewDlpCompliancePolicy'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Policy' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected dispatch' }
        $arguments = @{ $Filter = 'fixture' }
        { & $Getter -Raw @arguments } | Should -Throw '*-Raw cannot be combined*'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'reports service failures when filtering <Getter> by <Filter>' -ForEach @(
        @{ Getter = 'Get-PurviewDlpCompliancePolicy'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Policy' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ErrorData = [pscustomobject]@{ ErrorMessage = 'private-service-message' } }
        }
        $arguments = @{ $Filter = 'fixture' }
        $failure = { & $Getter @arguments } | Should -Throw '*Purview DataInsights reported an error*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-service-message'
    }
}

Describe 'DLP mutation target selection' {
    BeforeEach { Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @() } } }

    It 'dispatches the assigned rule identifier even when names overlap' {
        $inputRules = @{ ResultData = @(@{ Identity = 'Same'; RuleId = 'r1' }, @{ Identity = 'Same'; RuleId = 'r2' }) }
        $inputRules | Remove-PurviewDlpComplianceRule -Confirm:$false
        foreach ($id in 'r1','r2') {
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Parameters.Identity -eq $id
            }
        }
    }

    It 'keeps name-only records separate from assigned IDs in the same response' {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -eq 'Get-DlpComplianceRule') {
                return @{ value = @(@{ RuleId = 'r1'; Name = 'First' }, @{ Name = 'Second' }) }
            }
            @{ value = @() }
        }
        $batch = @{ value = @(@{ RuleId = 'r1' }, @{ Name = 'Second' }) }
        $result = $batch | Set-PurviewDlpComplianceRule -Priority 0 -PassThru -Confirm:$false
        $result.Name | Should -Be @('First', 'Second')
        foreach ($id in 'r1','Second') {
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $CmdletName -eq 'Set-DlpComplianceRule' -and $Parameters.Identity -eq $id
            }
        }
    }

    It 'accepts a policy readback with the assigned ID under a new name' {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @(@{ PolicyId = 'p1'; Name = 'New' }) } }
            @{ value = @() }
        }
        $result = @{ PolicyId = 'p1'; Name = 'Old' } | Set-PurviewDlpCompliancePolicy -Priority 0 -PassThru -Confirm:$false
        $result.Name | Should -Be 'New'
    }

    It 'requires the piped policy ID even when the readback name matches (<Scenario>)' -ForEach @(
        @{ Scenario = 'conflicting ID'; Row = @{ PolicyId = 'p2'; Name = 'p1' } }
        @{ Scenario = 'missing ID'; Row = @{ Name = 'p1' } }
    ) {
        Mock Start-Sleep -ModuleName PurviewInternals {}
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @($Row) } }
            @{ value = @() }
        }
        { @{ PolicyId = 'p1' } | Set-PurviewDlpCompliancePolicy -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-DlpCompliancePolicy'
        }
    }

    It 'rejects failed, duplicate and malformed batches before the first dispatch' {
        foreach ($batch in @(
            @{ ResultStatus = 'Failed'; value = @(@{ Name = 'Pilot' }) }
            @{ value = @(@{ RuleId = 'r1' }, @{ RuleId = 'R1' }) }
            @{ value = @(@{ RuleId = 'r1'; Guid = 'g1' }, @{ Guid = 'g1' }) }
            @{ value = @(@{ RuleId = 'r1' }, @{ RuleId = @('r2') }) }
        )) {
            { $batch | Set-PurviewDlpComplianceRule -Priority 0 -Confirm:$false } | Should -Throw
            { $batch | Remove-PurviewDlpComplianceRule -Confirm:$false } | Should -Throw
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }
}
