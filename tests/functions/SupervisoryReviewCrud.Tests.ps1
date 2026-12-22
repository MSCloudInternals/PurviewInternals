[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Supervisory review policy and rule writes' {
    BeforeDiscovery {
        $resources = @(
            @{
                Resource = 'SupervisoryReviewPolicy'; Remote = 'SupervisoryReviewPolicyV2'; IdField = 'PolicyId'
                Fields = @{ Comment = ''; Reviewers = @('reviewer1@example.test', 'reviewer2@example.test') }
                CreateFields = @{}
                UpdateFields = @{ AddReviewers = @('add@example.test'); RemoveReviewers = @('remove@example.test') }
            }
            @{
                Resource = 'SupervisoryReviewRule'; Remote = 'SupervisoryReviewRule'; IdField = 'RuleId'
                Fields = @{ Comment = ''; SamplingRate = 0; Condition = 'Example condition' }
                CreateFields = @{ Policy = 'Owner' }
                UpdateFields = @{}
            }
        )
        $operations = @(
            foreach ($resource in $resources) {
                foreach ($verb in 'New', 'Set', 'Remove') {
                    $resource + @{ Command = "${verb}-Purview$($resource.Resource)"; Backend = "${verb}-$($resource.Remote)"; Verb = $verb }
                }
            }
        )
        $targeted = $operations.Where({ $_.Verb -in 'Set', 'Remove' })
        $updates = $operations.Where({ $_.Verb -eq 'Set' })
        $readbacks = $operations.Where({ $_.Verb -in 'New', 'Set' })
        $extraParameters = $operations.Where({ $_.Verb -ne 'Remove' })
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:supervisoryReviewConnection = @{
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
        $writeArgs = switch ($Verb) {
            'New' { $Fields + $CreateFields + @{ Name = 'Pilot' } }
            'Set' { $Fields + $UpdateFields + @{ Identity = 'Pilot' } }
            'Remove' { @{ Identity = 'Pilot' } }
        }
        $assignedId = 'afacfaa2-31f5-425e-bc8e-f91e1bfde510'
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:supervisoryReviewConnection.Session
            $script:purviewPortalConnection = $script:supervisoryReviewConnection.Connection
            $script:purviewPortalHeaders = $script:supervisoryReviewConnection.Headers
            $script:purviewDisconnectEpoch = $script:supervisoryReviewConnection.Epoch
            $script:purviewConnectionRevision = $script:supervisoryReviewConnection.Revision
            Remove-Variable supervisoryReviewConnection -Scope Script
        }
    }

    It '<Command> sends the exact Ucc wire contract' -ForEach $operations {
        $expected = $writeArgs.Clone()
        if ($Verb -ne 'Remove') {
            $writeArgs.AdditionalParameters = @{ Keys = 'extra'; OtherOption = @{ Enabled = $false } }
            $expected += $writeArgs.AdditionalParameters
        }
        if ($Verb -eq 'Remove') {
            $expected.Confirm = $false
        }

        @(& $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false).Count | Should -Be 0

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $inputContract = (ConvertFrom-Json $Body -AsHashtable).CmdletInput
            $inputContract.CmdletName | Should -BeExactly $Backend
            $inputContract.Parameters.psbase.Count | Should -Be $expected.psbase.Count
            foreach ($key in $expected.psbase.Keys) {
                $inputContract.Parameters.Contains($key) | Should -BeTrue
                (ConvertTo-Json -InputObject $inputContract.Parameters[$key] -Compress) |
                    Should -BeExactly (ConvertTo-Json -InputObject $expected[$key] -Compress)
            }
            $Method -eq 'Post' -and
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand' -and
            $Headers['x-tid'] -eq 'target-tenant' -and $Headers['x-servicetype'] -eq 'Ucc' -and
            $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' -and
            $Headers.Referer -eq 'https://purview.microsoft.com/settings/application-settings/cc'
        }
    }

    It '<Command> previews with zero HTTP calls' -ForEach $operations {
        if ($Verb -ne 'Remove') {
            $writeArgs.PassThru = $true
        }
        @(& $Command @writeArgs -TenantId 'target-tenant' -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects reserved fields even when they shadow Keys' -ForEach $extraParameters {
        $reserved = @('Confirm', 'TenantId', 'Identity', 'Name', 'AdditionalHeaders') + $Fields.psbase.Keys + $UpdateFields.psbase.Keys
        if ($Resource -eq 'SupervisoryReviewRule') {
            $reserved += 'pOLICY'
        }
        foreach ($key in $reserved) {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'blocked' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> requires at least one update' -ForEach $updates {
        { & $Command -Identity 'Pilot' -PassThru -AdditionalParameters @{} -Confirm:$false } | Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts a getter record, scalar identity, and unambiguous dictionary envelope' -ForEach $targeted {
        $record = @{ Name = 'Pilot'; Identity = 'Display identity'; $IdField = $assignedId; Keys = 'shadow' }
        $readResponse = @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
            Content = ConvertTo-Json -InputObject @{ ResultData = @($record) } -Compress
        }
        Mock Invoke-WebRequest { $readResponse } -ModuleName PurviewInternals -ParameterFilter {
            $Body -and (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote"
        }
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        & "Get-Purview$Resource" -TenantId 'target-tenant' | & $Command @updateArgs -TenantId 'target-tenant' -Confirm:$false
        'Direct identity' | & $Command @updateArgs -Confirm:$false
        & $Command @updateArgs -InputObject @{ Keys = 'shadow'; ResultData = @($record) } -Confirm:$false

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            if ($Body) {
                $sent = (ConvertFrom-Json $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq $assignedId
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Body) {
                $sent = (ConvertFrom-Json $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq 'Direct identity'
            }
        }
    }

    It '<Command> rejects ambiguous or malformed input before dispatch' -ForEach $targeted {
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        $envelope = @{ Value = @(@{ Name = 'Pilot' }); $IdField = $null; Keys = 'shadow' }
        { & $Command @updateArgs -InputObject $envelope -Confirm:$false } | Should -Throw '*Ambiguous*'
        $malformed = @{ ResultData = @(@{ Name = 'Pilot' }, @{ Other = 'unknown' }) }
        { & $Command @updateArgs -InputObject $malformed -Confirm:$false } | Should -Throw '*without an identity*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops after active tenant drift with an explicit tenant override' -ForEach $operations {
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

    It '<Command> redacts nested Admin API errors' -ForEach $operations {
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

    It '<Command> reads back the verified record through its getter' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        Mock $getter {
            [pscustomobject]@{ Name = 'Pilot'; $IdField = $assignedId; Policy = 'Owner' }
        } -ModuleName PurviewInternals
        (& $Command @writeArgs -TenantId 'target-tenant' -PassThru -Confirm:$false).$IdField | Should -Be $assignedId
        if ($Resource -eq 'SupervisoryReviewRule' -and $Verb -eq 'New') {
            Should -Invoke $getter -Exactly -Times 1 -ModuleName PurviewInternals -ParameterFilter {
                $Policy -eq 'Owner' -and $TenantId -eq 'target-tenant'
            }
        }
        else {
            Should -Invoke $getter -Exactly -Times 1 -ModuleName PurviewInternals -ParameterFilter {
                $TenantId -eq 'target-tenant' -and $Raw
            }
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> bounds lookup retries and rejects conflicting assigned IDs' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        $ack = @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
            Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; $IdField = $assignedId }) } -Compress
        }
        Mock Invoke-WebRequest { $ack } -ModuleName PurviewInternals
        Mock $getter {
            @{ value = @(@{ Name = 'Pilot'; $IdField = 'conflicting-id'; Policy = 'Owner' }) }
        } -ModuleName PurviewInternals
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke $getter -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects a write acknowledgement for a different name' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        Mock $getter {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Other"}]}' }
        } -ModuleName PurviewInternals
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke $getter -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects a <Shape> before dispatch' -ForEach @(
        foreach ($operation in $targeted) {
            $operation + @{ Shape = 'duplicate JSON key'; Envelope = @{ ResultData = '[{"Name":"A","Name":"B"}]' }; ErrorPattern = '*could not be decoded*' }
            $operation + @{ Shape = 'dual envelope'; Envelope = @{ Value = @(@{ Name = 'A' }); ResultData = '[{"Name":"B"}]' }; ErrorPattern = '*Ambiguous*' }
            $operation + @{ Shape = 'nested native envelope'; Envelope = @{ Value = @(@{ Name = 'A' }, @{ ResultData = @(@{ Name = 'B' }) }) }; ErrorPattern = '*nested envelopes*' }
            $operation + @{ Shape = 'nested encoded envelope'; Envelope = @{ ResultData = '[{"Name":"A"},{"Value":[{"Name":"B"}]}]' }; ErrorPattern = '*nested envelopes*' }
            $operation + @{ Shape = 'truncated ResultData'; Envelope = @{ Keys = 'shadow'; Name = 'outer'; ResultData = '[{"Name":"private-marker"' }; ErrorPattern = '*could not be decoded*' }
            $operation + @{ Shape = 'truncated value'; Envelope = @{ Name = 'outer'; value = '{' }; ErrorPattern = '*could not be decoded*' }
        }
    ) {
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        { & $Command @updateArgs -InputObject $Envelope -Confirm:$false } | Should -Throw $ErrorPattern
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects getter responses with <Shape> before policy writes can dispatch' -ForEach @(
        @{ Shape = 'dual envelopes'; Reply = '{"value":[{"Name":"A"}],"ResultData":[{"Name":"B"}]}' }
        @{ Shape = 'an outer policy GUID'; Reply = '{"PolicyGuid":"outer","ResultData":[{"Name":"Inner"}]}' }
        @{ Shape = 'an ambiguous envelope after a valid record'; Reply = '{"value":[{"Name":"A"},{"RuleId":"outer","ResultData":[{"Name":"B"}],"value":[]}]}' }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewPolicyV2' }

        { Get-PurviewSupervisoryReviewPolicy | Set-PurviewSupervisoryReviewPolicy -Comment Updated -Confirm:$false } |
            Should -Throw '*Ambiguous compliance response*'
        { Get-PurviewSupervisoryReviewPolicy | Remove-PurviewSupervisoryReviewPolicy -Confirm:$false } |
            Should -Throw '*Ambiguous compliance response*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -ne 'Get-SupervisoryReviewPolicyV2'
        }
    }

    It '<Command> dispatches distinct opaque IDs for records sharing a name and identity' -ForEach $targeted {
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        @(
            @{ Name = 'Pilot'; Identity = 'Pilot'; $IdField = 'opaque-23' }
            @{ Name = 'Pilot'; Identity = 'Pilot'; $IdField = 'opaque-24' }
        ) | & $Command @updateArgs -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        foreach ($opaqueId in 'opaque-23', 'opaque-24') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq $opaqueId
            }
        }
    }

    It '<Command> confirms an opaque identity from the <Evidence> and keeps explicit Name canonical' -ForEach @(
        foreach ($update in $updates) {
            foreach ($evidence in 'acknowledgement and readback', 'readback only') {
                $update + @{ Evidence = $evidence }
            }
        }
    ) {
        $resourceRecord = @{ Name = 'Pilot'; $IdField = 'opaque-23' }
        $acknowledgement = if ($Evidence -eq 'readback only') { @{} } else { $resourceRecord }
        $reply = ConvertTo-Json -InputObject @{ value = @($acknowledgement) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        Mock "Get-Purview$Resource" { @{ value = @($resourceRecord) } } -ModuleName PurviewInternals

        (& $Command @Fields -Identity 'opaque-23' -PassThru -Confirm:$false).Name | Should -Be 'Pilot'
        { & $Command @Fields -Name 'opaque-23' -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
    }

    It 'rejects a readback that only matches the direct identity through DisplayName' {
        Mock Get-PurviewSupervisoryReviewRule {
            @{ value = @(@{ Name = 'Other'; DisplayName = 'Pilot'; RuleId = 'opaque-23' }) }
        } -ModuleName PurviewInternals
        { Set-PurviewSupervisoryReviewRule -Identity Pilot -Comment Updated -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewSupervisoryReviewRule -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'requires readback to corroborate an opaque identity used to resolve a different rule name' {
        $reply = '{"value":[{"Identity":"opaque-23","Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        Mock Get-PurviewSupervisoryReviewRule {
            @{ Name = 'Pilot'; Identity = 'opaque-24'; Guid = '11111111-1111-1111-1111-111111111111' }
        } -ModuleName PurviewInternals
        { Set-PurviewSupervisoryReviewRule -Identity 'opaque-23' -Comment Updated -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewSupervisoryReviewRule -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'rejects contradictory policy <Category> in the <Stage>' -ForEach @(
        foreach ($stage in 'write', 'readback') {
            @{ Stage = $stage; Category = 'GUIDs'; Requested = 'Owner'; Contradiction = @{ PolicyGuid = '22222222-2222-2222-2222-222222222222' } }
            @{ Stage = $stage; Category = 'names'; Requested = '11111111-1111-1111-1111-111111111111'; Contradiction = @{ PolicyName = 'Other' } }
        }
    ) {
        $policyRecord = @{ Name = 'Pilot'; Policy = 'Owner'; PolicyId = '11111111-1111-1111-1111-111111111111' }
        $writeRecord = $policyRecord.Clone()
        $readRecord = $policyRecord.Clone()
        if ($Stage -eq 'write') { $writeRecord += $Contradiction } else { $readRecord += $Contradiction }
        $reply = ConvertTo-Json -InputObject @{ value = @($writeRecord) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        Mock Get-PurviewSupervisoryReviewRule { $readRecord } -ModuleName PurviewInternals

        { New-PurviewSupervisoryReviewRule -Name Pilot -Policy $Requested -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        $reads = if ($Stage -eq 'write') { 0 } else { 3 }
        Should -Invoke Get-PurviewSupervisoryReviewRule -ModuleName PurviewInternals -Exactly -Times $reads
    }

    It 'rejects wrong or conflicting ownership during supervisory review rule creation and pipeline updates' {
        Mock Get-PurviewSupervisoryReviewRule {
            @{ value = @(@{ Name = 'Pilot'; RuleId = $assignedId; Policy = 'Owner'; PolicyName = 'Wrong' }) }
        } -ModuleName PurviewInternals
        { New-PurviewSupervisoryReviewRule -Name Pilot -Policy Owner -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { @{ Name = 'Pilot'; RuleId = $assignedId; Policy = 'Owner' } | Set-PurviewSupervisoryReviewRule -Comment 'Updated' -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewSupervisoryReviewRule -ModuleName PurviewInternals -Exactly -Times 6
    }

    It 'rejects duplicate matches during create readback' {
        Mock Get-PurviewSupervisoryReviewPolicy {
            @{ value = @(@{ Name = 'Pilot'; PolicyId = 'first' }, @{ Name = 'Pilot'; PolicyId = 'second' }) }
        } -ModuleName PurviewInternals
        { New-PurviewSupervisoryReviewPolicy -Name Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewSupervisoryReviewPolicy -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'verifies a created rule through the real getter when another policy has a rule with the same name' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot","RuleId":"other-rule","Policy":"Other"},{"Name":"Pilot","RuleId":"created-rule","Policy":"Owner"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewRule'
        }
        $result = New-PurviewSupervisoryReviewRule -Name Pilot -Policy Owner -TenantId 'target-tenant' -PassThru
        $result.RuleId | Should -BeExactly 'created-rule'
        $result.Policy | Should -BeExactly 'Owner'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand'
        }
    }

    It 'rejects a whitespace entry in <Parameter> on <Command>' -ForEach @(
        @{ Command = 'New-PurviewSupervisoryReviewPolicy'; Target = @{ Name = 'Pilot' }; Parameter = 'Reviewers' }
        foreach ($parameter in 'Reviewers', 'AddReviewers', 'RemoveReviewers') {
            @{ Command = 'Set-PurviewSupervisoryReviewPolicy'; Target = @{ Identity = 'Pilot' }; Parameter = $parameter }
        }
    ) {
        $arguments = $Target + @{ $Parameter = @('reviewer@example.test', '  ') }
        { & $Command @arguments -Confirm:$false } | Should -Throw '*Reviewer values must be nonblank*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'verifies a policy GUID through the getter and carries it through a pipeline update' {
        $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; PolicyGuid = $assignedId }) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals

        (New-PurviewSupervisoryReviewPolicy -Name Pilot -PassThru).PolicyGuid | Should -Be $assignedId
        (Get-PurviewSupervisoryReviewPolicy -Identity $assignedId |
            Set-PurviewSupervisoryReviewPolicy -Comment Updated -PassThru).PolicyGuid | Should -Be $assignedId

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 5
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json $Body).CmdletInput
            $sent.CmdletName -eq 'Set-SupervisoryReviewPolicyV2' -and $sent.Parameters.Identity -eq $assignedId
        }
    }

    It '<Command> aborts a getter pipeline on <Shape> before any write' -ForEach @(
        foreach ($operation in $targeted) {
            $field = if ($operation.Resource -eq 'SupervisoryReviewPolicy') { 'PolicyGuid' } else { 'RuleId' }
            $duplicate = '[{"Name":"Valid"},{"' + $field + '":"private-marker","' + $field + '":"last"}]'
            $operation + @{ Shape = 'duplicate HTTP property'; Reply = '{"value":' + $duplicate + '}'; Pattern = '*InvokeCommand request failed*' }
            foreach ($envelope in 'ResultData', 'value') {
                $operation + @{
                    Shape = "duplicate property in encoded $envelope"
                    Reply = ConvertTo-Json -InputObject @{ $envelope = $duplicate } -Compress
                    Pattern = '*could not be decoded*'
                }
            }
            $operation + @{
                Shape = 'malformed encoded envelope after a valid record'
                Reply = '{"value":[{"Name":"Valid"},{"Name":"outer","ResultData":"[{\"Name\":\"private-marker\""}]}'
                Pattern = '*could not be decoded*'
            }
        }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote" }
        $updateArgs = if ($Verb -eq 'Set') { @{ Comment = 'Updated' } } else { @{} }

        $failure = { & "Get-Purview$Resource" | & $Command @updateArgs -Confirm:$false } | Should -Throw $Pattern -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-marker'
        ($global:Error | Out-String) | Should -Not -Match 'private-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> rejects a malformed acknowledgement without PassThru' -ForEach $operations {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ ResultData = '{"ErrorData":{"ErrorMessage":"private-marker"' } -Compress
            }
        } -ModuleName PurviewInternals
        $failure = { & $Command @writeArgs -Confirm:$false } | Should -Throw '*could not be decoded*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects policy aliases that disagree before dispatch' -ForEach $targeted.Where({ $_.Resource -eq 'SupervisoryReviewPolicy' }) {
        $record = @{ Name = 'Pilot'; PolicyId = $assignedId; PolicyGuid = '22222222-2222-2222-2222-222222222222' }
        $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Earlier' }, $record) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewPolicyV2' }
        $updateArgs = if ($Verb -eq 'Set') { @{ Comment = 'Updated' } } else { @{} }

        { $record | & $Command @updateArgs -Confirm:$false } | Should -Throw '*Conflicting compliance policy identifiers*'
        { Get-PurviewSupervisoryReviewPolicy -Identity $record.PolicyGuid | & $Command @updateArgs -Confirm:$false } |
            Should -Throw '*Conflicting compliance policy identifiers*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It 'rejects policy aliases that disagree during <Stage> verification' -ForEach @(
        @{ Stage = 'acknowledgement'; Reads = 0 }
        @{ Stage = 'readback'; Reads = 1 }
    ) {
        $record = @{ Name = 'Pilot'; PolicyId = $assignedId }
        $contradictory = $record + @{ PolicyGuid = '22222222-2222-2222-2222-222222222222' }
        Mock Invoke-WebRequest {
            $isRead = (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewPolicyV2'
            $responseRecord = if ($isRead -eq ($Stage -eq 'readback')) { $contradictory } else { $record }
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($responseRecord) } -Compress
            }
        } -ModuleName PurviewInternals

        { Set-PurviewSupervisoryReviewPolicy -Identity $assignedId -Comment Updated -PassThru } |
            Should -Throw '*Conflicting compliance policy identifiers*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times ($Reads + 1)
    }

    It '<Command> rejects contradictory ownership by <Evidence> before dispatch without PassThru' -ForEach @(
        foreach ($operation in $targeted.Where({ $_.Resource -eq 'SupervisoryReviewRule' })) {
            $operation + @{ Evidence = 'name'; OwnerFields = @{ PolicyName = 'Wrong' } }
            $operation + @{ Evidence = 'GUID'; OwnerFields = @{ PolicyId = '11111111-1111-1111-1111-111111111111'; PolicyGuid = '22222222-2222-2222-2222-222222222222' } }
            $operation + @{ Evidence = 'mixed ID types'; OwnerFields = @{ PolicyId = 'opaque-A'; PolicyGuid = '22222222-2222-2222-2222-222222222222' } }
        }
    ) {
        $record = @{ Name = 'Pilot'; RuleId = 'rule-1'; Policy = 'Owner' } + $OwnerFields
        $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Earlier'; Policy = 'Owner' }, $record) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewRule' }
        $updateArgs = if ($Verb -eq 'Set') { @{ Comment = 'Updated' } } else { @{} }

        { @{ value = @(@{ Name = 'Earlier' }, $record) } | & $Command @updateArgs -Confirm:$false } |
            Should -Throw '*Conflicting compliance rule policy ownership*'
        { Get-PurviewSupervisoryReviewRule -Policy Owner | & $Command @updateArgs -Confirm:$false } |
            Should -Throw '*Conflicting compliance rule policy ownership*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> requires a canonical Name when readback only matches by <Evidence>' -ForEach @(
        foreach ($operation in $updates) {
            $operation + @{ Evidence = 'DisplayName'; Record = @{ DisplayName = 'Pilot'; $operation.IdField = 'different' } }
            $operation + @{ Evidence = 'assigned ID'; Record = @{ $operation.IdField = 'Pilot' } }
        }
    ) {
        $reply = ConvertTo-Json -InputObject @{ value = @($Record) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote" }

        { & $Command -Name Pilot -Comment Updated -PassThru } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> rejects contradictory policy aliases when <ArrayField> is an array' -ForEach @(
        foreach ($operation in $targeted.Where({ $_.Resource -eq 'SupervisoryReviewPolicy' })) {
            foreach ($field in 'PolicyId', 'PolicyGuid') {
                $operation + @{ ArrayField = $field }
            }
        }
    ) {
        $record = @{ Name = 'Pilot'; PolicyId = $assignedId; PolicyGuid = '22222222-2222-2222-2222-222222222222' }
        $selectedId = $record[$ArrayField]
        $record[$ArrayField] = @($selectedId)
        $reply = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 5 -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewPolicyV2' }
        $updateArgs = if ($Verb -eq 'Set') { @{ Comment = 'Updated' } } else { @{} }

        { $record | & $Command @updateArgs -Confirm:$false } | Should -Throw '*must be scalar identifiers*'
        { Get-PurviewSupervisoryReviewPolicy -Identity $selectedId | & $Command @updateArgs -Confirm:$false } |
            Should -Throw '*must be scalar identifiers*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> compares <WriteField> from the acknowledgement with <ReadField> in readback' -ForEach @(
        foreach ($operation in $readbacks.Where({ $_.Resource -eq 'SupervisoryReviewPolicy' })) {
            $operation + @{ WriteField = 'PolicyId'; ReadField = 'PolicyGuid' }
            $operation + @{ WriteField = 'PolicyGuid'; ReadField = 'PolicyId' }
        }
    ) {
        $writeReply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; $WriteField = $assignedId }) } -Compress
        $readRecord = @{ Name = 'Pilot'; Guid = $assignedId; $ReadField = '22222222-2222-2222-2222-222222222222' }
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $writeReply }
        } -ModuleName PurviewInternals
        Mock Get-PurviewSupervisoryReviewPolicy { $readRecord } -ModuleName PurviewInternals

        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        $readRecord[$ReadField] = $assignedId
        (& $Command @writeArgs -PassThru -Confirm:$false).$ReadField | Should -Be $assignedId
        Should -Invoke Get-PurviewSupervisoryReviewPolicy -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'compares the input policy alias with the acknowledgement before readback' {
        $inputRecord = @{ Name = 'Pilot'; PolicyGuid = $assignedId }
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot","PolicyId":"22222222-2222-2222-2222-222222222222"}]}'
            }
        } -ModuleName PurviewInternals
        { $inputRecord | Set-PurviewSupervisoryReviewPolicy -Comment Updated -PassThru } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects mixed opaque and GUID ownership in rule <Stage> evidence' -ForEach @(
        @{ Stage = 'acknowledgement'; Reads = 0 }
        @{ Stage = 'readback'; Reads = 3 }
    ) {
        $readRecord = @{ Name = 'Pilot'; PolicyId = 'opaque-A'; PolicyName = 'Owner' }
        $writeRecord = $readRecord.Clone()
        $contradiction = '22222222-2222-2222-2222-222222222222'
        if ($Stage -eq 'acknowledgement') { $writeRecord.PolicyGuid = $contradiction } else { $readRecord.PolicyGuid = $contradiction }
        $reply = ConvertTo-Json -InputObject @{ value = @($writeRecord) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        Mock Get-PurviewSupervisoryReviewRule { $readRecord } -ModuleName PurviewInternals

        { New-PurviewSupervisoryReviewRule -Name Pilot -Policy Owner -PassThru } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Get-PurviewSupervisoryReviewRule -ModuleName PurviewInternals -Exactly -Times $Reads
    }

    It 'accepts a policy name and a matching opaque policy ID on rule readback' {
        $record = @{ Name = 'Pilot'; RuleId = 'r1'; PolicyName = 'Owner'; PolicyId = 'opaque-A' }
        $reply = ConvertTo-Json -InputObject @{ value = @($record) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        foreach ($policy in 'Owner', 'opaque-A') {
            (New-PurviewSupervisoryReviewRule -Name Pilot -Policy $policy -PassThru).PolicyId | Should -Be 'opaque-A'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'rejects a truncated JSON <Shape> in <Collection> before mutation and in an acknowledgement' -ForEach @(
        foreach ($collection in 'native ResultData', 'encoded ResultData', 'native value', 'encoded value', 'a top-level array') {
            @{ Collection = $collection; Shape = 'object'; Prefix = '' }
            @{ Collection = $collection; Shape = 'array'; Prefix = '[' }
        }
    ) {
        $records = @(@{ Name = 'Pilot'; RuleId = 'p1' }, ($Prefix + '{"ErrorData":{"ErrorMessage":"PRIVATE_MARKER"'))
        $encoded = ConvertTo-Json -InputObject $records -Compress
        $payload = switch ($Collection) {
            'native ResultData' { @{ ResultData = $records } }
            'encoded ResultData' { @{ ResultData = $encoded } }
            'native value' { @{ value = $records } }
            'encoded value' { @{ value = $encoded } }
            'a top-level array' { ,$records }
        }
        $reply = ConvertTo-Json -InputObject $payload -Depth 5 -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals

        $failure = { Get-PurviewSupervisoryReviewRule | Remove-PurviewSupervisoryReviewRule -Confirm:$false } |
            Should -Throw '*could not be decoded*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'PRIVATE_MARKER'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -ne 'Get-SupervisoryReviewRule'
        }
        $failure = { Set-PurviewSupervisoryReviewRule -Identity Pilot -Comment Updated } |
            Should -Throw '*could not be decoded*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'PRIVATE_MARKER'
        ($global:Error | Out-String) | Should -Not -Match 'PRIVATE_MARKER'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'preserves a full error history while reading and acknowledging bracketed scalars across collections' {
        $records = @('[draft]', @{ Name = 'Pilot'; RuleId = 'p1'; value = '[draft]' }, '{pending}')
        $encoded = ConvertTo-Json -InputObject $records -Compress
        $replies = @(
            $encoded
            ConvertTo-Json -InputObject @{ value = $records } -Depth 5 -Compress
            ConvertTo-Json -InputObject @{ value = $encoded } -Compress
        )
        $originalErrors = $global:Error.ToArray()
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        try {
            $global:Error.Clear()
            foreach ($number in 1..256) {
                Write-Error "history entry $number" -ErrorAction SilentlyContinue
            }
            $previousErrors = $global:Error.ToArray()
            $previousErrors.Count | Should -Be 256
            foreach ($reply in $replies) {
                $output = @(Get-PurviewSupervisoryReviewRule)
                $output.Count | Should -Be 1
                $output[0].value | Should -BeExactly '[draft]'
                Set-PurviewSupervisoryReviewRule -Identity p1 -Comment Updated
                $global:Error.Count | Should -Be 256
                for ($index = 0; $index -lt 256; $index++) {
                    [object]::ReferenceEquals($global:Error[$index], $previousErrors[$index]) | Should -BeTrue
                }
            }
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
    }
}
