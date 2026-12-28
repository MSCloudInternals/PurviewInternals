[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Exchange journal rule lifecycle' {
    BeforeDiscovery {
        $operations = @(
            foreach ($verb in 'New', 'Set', 'Enable', 'Disable', 'Remove') {
                @{ Command = "$verb-PurviewJournalRule"; Backend = "$verb-JournalRule"; Verb = $verb }
            }
        )
        $targeted = $operations.Where({ $_.Verb -ne 'New' })
        $readbacks = $operations.Where({ $_.Verb -ne 'Remove' })
        $extraParameters = $operations.Where({ $_.Verb -in 'New', 'Set' })
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:journalRuleConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'active-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        $updateArgs = if ($Verb -eq 'Set') {
            @{ JournalEmailAddress = 'archive@example.test'; Recipient = 'pilot@example.test'; Scope = 'Internal'; Enabled = $false }
        }
        else { @{} }
        $writeArgs = if ($Verb -eq 'New') {
            @{ Name = 'Pilot'; JournalEmailAddress = 'archive@example.test'; Recipient = 'pilot@example.test'; Scope = 'Global'; Enabled = $false }
        }
        else { $updateArgs + @{ Identity = 'Pilot' } }
        $assignedId = 'afacfaa2-31f5-425e-bc8e-f91e1bfde510'
        $otherId = '36a6cd6c-d4ae-4e36-b06d-5c283d4368bd'
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:journalRuleConnection.Session
            $script:purviewPortalConnection = $script:journalRuleConnection.Connection
            $script:purviewPortalHeaders = $script:journalRuleConnection.Headers
            $script:purviewDisconnectEpoch = $script:journalRuleConnection.Epoch
            $script:purviewConnectionRevision = $script:journalRuleConnection.Revision
            Remove-Variable journalRuleConnection -Scope Script
        }
    }

    It '<Command> sends the exact Exchange wire contract' -ForEach $operations {
        $expected = $writeArgs.Clone()
        if ($Verb -in 'New', 'Set') {
            $writeArgs.AdditionalParameters = @{ Keys = 'extra'; OtherOption = @{ Enabled = $true } }
            $expected += $writeArgs.AdditionalParameters
        }
        if ($Verb -in 'Disable', 'Remove') {
            $expected.Confirm = $false
        }

        @(& $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $request = (ConvertFrom-Json $Body -AsHashtable).CmdletInput
            $request.CmdletName | Should -BeExactly $Backend
            $request.Parameters.psbase.Count | Should -Be $expected.psbase.Count
            foreach ($key in $expected.psbase.Keys) {
                $request.Parameters.Contains($key) | Should -BeTrue
                (ConvertTo-Json -InputObject $request.Parameters[$key] -Compress) |
                    Should -BeExactly (ConvertTo-Json -InputObject $expected[$key] -Compress)
            }
            $Method -eq 'Post' -and
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand' -and
                $Headers['x-tid'] -eq 'target-tenant' -and -not $Headers.ContainsKey('x-servicetype') -and
                $Headers['x-clientpage'] -eq 'datalifecyclemanagementexchangejournalrules@datagovernance' -and
                $Headers.Referer -eq 'https://purview.microsoft.com/datalifecyclemanagement/exchange/journalrules'
        }
    }

    It '<Command> previews with zero HTTP calls' -ForEach $operations {
        if ($Verb -ne 'Remove') {
            $writeArgs.PassThru = $true
        }
        @(& $Command @writeArgs -TenantId 'target-tenant' -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects reserved parameters even with Keys shadowing' -ForEach $extraParameters {
        foreach ($key in 'Confirm', 'TenantId', 'Identity', 'Name', 'AdditionalHeaders', 'ExcludeDefaultHeaders', 'Recipient', 'Scope', 'Enabled', 'JournalEmailAddress') {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'blocked' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects an empty Set before dispatch' {
        { Set-PurviewJournalRule -Name Pilot -AdditionalParameters @{} -WhatIf } | Should -Throw '*at least one update*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts pipeline strings and authoritative getter records' -ForEach $targeted {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = "{`"value`":[{`"Name`":`"Pilot`",`"Identity`":`"Pilot`",`"Guid`":`"$assignedId`"}]}" }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }

        'Pilot', 'Second' | & $Command @updateArgs -Confirm:$false
        (Get-PurviewJournalRule).JournalRules | & $Command @updateArgs -Confirm:$false
        & $Command @updateArgs -InputObject @{ Keys = 'shadow'; ResultData = "[{`"Guid`":`"$assignedId`",`"Name`":`"Pilot`"}]" } -Confirm:$false

        foreach ($identity in 'Pilot', 'Second', $assignedId) {
            $count = if ($identity -eq $assignedId) { 2 } else { 1 }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $count -ParameterFilter {
                $request = (ConvertFrom-Json $Body).CmdletInput
                $request.CmdletName -eq $Backend -and $request.Parameters.Identity -eq $identity
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 6
    }

    It '<Command> rejects malformed, duplicate and ambiguous input envelopes before dispatch' -ForEach $targeted {
        $invalid = @(
            @{ Keys = 'shadow'; Identity = $null; Value = @(@{ Name = 'Pilot' }) }
            @{ Name = 'Pilot'; ResultData = '[{"Name":"Other"}]' }
            @{ Value = @(@{ Name = 'Pilot' }); ResultData = '[{"Name":"Other"}]' }
            @{ ResultData = '[{"Identity":"Pilot","Identity":"Other"}]' }
            @{ ResultData = '[{"Identity":"Pilot","identity":"Other"}]' }
            @{ ResultData = '[{"Identity":"Pilot"}' }
        )
        foreach ($inputRecord in $invalid) {
            { & $Command @updateArgs -InputObject $inputRecord -Confirm:$false } | Should -Throw
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops after active tenant drift with an explicit override' -ForEach $operations {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'different-active-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        if ($Verb -ne 'Remove') {
            $writeArgs.PassThru = $true
        }
        { & $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false } | Should -Throw '*connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> redacts nested write errors' -ForEach $operations {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"ErrorMessage\":\"private-tenant-marker\"}}]}]"}'
            }
        } -ModuleName PurviewInternals
        $failure = { & $Command @writeArgs -Confirm:$false } | Should -Throw "*$Backend*failed*" -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-tenant-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> reads back the rule over the same Exchange route and tenant' -ForEach $readbacks {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"ResultData":"[{\"Name\":\"Pilot\",\"Enabled\":true}]"}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }

        $result = @(& $Command @writeArgs -TenantId 'target-tenant' -PassThru -Confirm:$false)
        $result.Count | Should -Be 1
        $result[0].Name | Should -BeExactly 'Pilot'
        $result[0].Enabled | Should -BeTrue
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $request = (ConvertFrom-Json $Body -AsHashtable).CmdletInput
            $request.CmdletName -eq 'Get-JournalRule' -and -not $request.Contains('Parameters') -and
                $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand' -and
                $Headers['x-tid'] -eq 'target-tenant' -and -not $Headers.ContainsKey('x-servicetype') -and
                $Headers['x-clientpage'] -eq 'datalifecyclemanagementexchangejournalrules@datagovernance' -and
                $Headers.Referer -eq 'https://purview.microsoft.com/datalifecyclemanagement/exchange/journalrules'
        }
    }

    It '<Command> bounds retries for a same-name record with a conflicting GUID' -ForEach $readbacks {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = "{`"value`":[{`"Name`":`"Pilot`",`"Guid`":`"$assignedId`"}]}" }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend }
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = "{`"value`":[{`"Name`":`"Pilot`",`"Guid`":`"$otherId`"}]}" }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> distinguishes explicit Name from direct Identity during readback' -ForEach $targeted.Where({ $_.Verb -ne 'Remove' }) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Canonical","Identity":"Alias"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }
        (& $Command @updateArgs -Identity Alias -PassThru).Name | Should -BeExactly 'Canonical'
        { & $Command @updateArgs -Name Alias -PassThru } | Should -Throw '*could not confirm a unique record*'
        (& $Command @updateArgs -Name Canonical -PassThru).Name | Should -BeExactly 'Canonical'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $request = (ConvertFrom-Json $Body -AsHashtable).CmdletInput
            $request.CmdletName -eq $Backend -and $request.Parameters.Identity -eq 'Alias' -and
                -not $request.Parameters.Contains('Name')
        }
    }

    It 'fails closed on <Shape> in Get and PassThru' -ForEach @(
        @{ Shape = 'native record-envelope ambiguity'; Payload = '{"Name":"Pilot","value":[{"Name":"Pilot"}]}' }
        @{ Shape = 'encoded record-envelope ambiguity'; Payload = '{"Name":"Pilot","ResultData":"[{\"Name\":\"Pilot\"}]"}' }
        @{ Shape = 'dual envelopes'; Payload = '{"value":[{"Name":"Pilot"}],"ResultData":"[{\"Name\":\"Pilot\"}]"}' }
        @{ Shape = 'encoded duplicate keys'; Payload = '{"ResultData":"[{\"Name\":\"Pilot\",\"Name\":\"Other\"}]"}' }
        @{ Shape = 'native duplicate keys'; Payload = '{"value":[{"Name":"Pilot","name":"Other"}]}' }
        @{ Shape = 'malformed encoded JSON'; Payload = '{"ResultData":"[{\"Name\":\"private-tenant-marker\"}"}' }
        @{ Shape = 'nested read error'; Payload = '{"ResultData":"[{\"ErrorData\":{\"ErrorMessage\":\"private-tenant-marker\"}}]"}' }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Payload }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }

        $getFailure = { Get-PurviewJournalRule } | Should -Throw -PassThru
        $readbackFailure = { Enable-PurviewJournalRule Pilot -PassThru } | Should -Throw -PassThru
        ($getFailure, $readbackFailure | Out-String) | Should -Not -Match 'private-tenant-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'rejects multiple matching readback records immediately' {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Pilot"},{"Name":"Pilot"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }
        { Disable-PurviewJournalRule Pilot -PassThru } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }
    It '<Command> prefers opaque rule and immutable identifiers over display identity' -ForEach $targeted {
        @(
            @{ Name = 'Pilot'; Identity = 'Pilot'; RuleId = 'rule-1' }
            @{ RuleId = 'rule-2' }
            @{ Identity = 'Pilot'; ImmutableIdentity = 'immutable-1' }
            @{ Identity = 'Pilot'; ImmutableId = 'immutable-2' }
        ) | & $Command @updateArgs -Confirm:$false

        foreach ($expected in 'rule-1', 'rule-2', 'immutable-1', 'immutable-2') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $request = (ConvertFrom-Json $Body).CmdletInput
                $request.CmdletName -eq $Backend -and $request.Parameters.Identity -eq $expected
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> rejects a conflicting RuleId even when other evidence matches' -ForEach $readbacks {
        foreach ($guidEvidence in @('', ',"Guid":"11111111-1111-1111-1111-111111111111"')) {
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[{"Name":"Pilot","RuleId":"rule-1"' + $guidEvidence + '}]}'
                }
            } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend }
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[{"Name":"Pilot","RuleId":"rule-2"' + $guidEvidence + '}]}'
                }
            } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }
            { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 8
    }

    It '<Command> reads back by a direct opaque RuleId' -ForEach $readbacks.Where({ $_.Verb -ne 'New' }) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Pilot","RuleId":"rule-1"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-JournalRule' }

        (& $Command @updateArgs -Identity 'rule-1' -PassThru).RuleId | Should -BeExactly 'rule-1'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'excludes a mixed-case inherited service header on Exchange requests and preserves it on Ucc writes' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['X-ServiceType'] = 'Ucc'
        }
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Start-ComplianceSearch') {
                $Headers['x-servicetype'] | Should -BeExactly 'Ucc'
            }
            else {
                $Headers.ContainsKey('x-servicetype') | Should -BeFalse
                $WebSession.Headers.ContainsKey('x-servicetype') | Should -BeFalse
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Pilot","VoicemailJournalingEnabled":false}]}' }
        } -ModuleName PurviewInternals

        (Enable-PurviewJournalRule Pilot -PassThru).Name | Should -BeExactly 'Pilot'
        (Get-PurviewJournalRule).RuleCount | Should -Be 1
        Start-PurviewComplianceSearch Pilot
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 5
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['X-ServiceType'] | Should -BeExactly 'Ucc'
        }
    }

    It 'redacts nested transport configuration errors' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"ErrorData":{"ErrorMessage":"private-tenant-marker"}}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-TransportConfig' }

        $failure = { Get-PurviewJournalRule } | Should -Throw '*Get-TransportConfig failed*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-tenant-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'accepts an explicit tenant with a session that has no active tenant metadata' {
        InModuleScope PurviewInternals {
            $script:purviewPortalConnection = $null
        }

        (Get-PurviewJournalRule -TenantId 'target-tenant').RuleCount | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand'
        }
    }

    It 'rejects active tenant drift after <DriftAt> even with an explicit tenant' -ForEach @(
        @{ DriftAt = 'Get-JournalRule'; Calls = 1 }
        @{ DriftAt = 'Get-TransportConfig'; Calls = 2 }
    ) {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'different-active-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $DriftAt }

        { Get-PurviewJournalRule -TenantId 'target-tenant' } | Should -Throw '*connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $Calls
    }
}
