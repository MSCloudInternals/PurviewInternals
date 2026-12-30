[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Exchange retention policy and tag CRUD' {
    BeforeDiscovery {
        $resources = @(
            @{
                Resource = 'ExchangeRetentionPolicy'; Remote = 'RetentionPolicy'; Route = 'retentionpolicies'
                Fields = @{ RetentionPolicyTagLinks = @('Archive after one year', 'Never Delete') }
                CreateFields = @{}
            }
            @{
                Resource = 'ExchangeRetentionTag'; Remote = 'RetentionPolicyTag'; Route = 'retentiontags'
                Fields = @{
                    RetentionEnabled = $false; AgeLimitForRetention = '365.00:00:00'
                    RetentionAction = 'MoveToArchive'; Comment = ''
                }
                CreateFields = @{ Type = 'Personal' }
            }
        )
        $operations = @(
            foreach ($resource in $resources) {
                foreach ($verb in 'New', 'Set', 'Remove') {
                    $resource + @{ Command = "${verb}-Purview$($resource.Resource)"; Backend = "${verb}-$($resource.Remote)"; Verb = $verb }
                }
            }
        )
        $getters = foreach ($resource in $resources) {
            $resource + @{ Getter = "Get-Purview$($resource.Resource)"; Backend = "Get-$($resource.Remote)" }
        }
        $targeted = $operations.Where({ $_.Verb -in 'Set', 'Remove' })
        $updates = $operations.Where({ $_.Verb -eq 'Set' })
        $readbacks = $operations.Where({ $_.Verb -in 'New', 'Set' })
        $extraParameters = $operations.Where({ $_.Verb -ne 'Remove' })
    }

    BeforeAll {
        . "$PSScriptRoot/../assets/ComplianceAdminFailure.ps1"
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:exchangeRetentionConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalSession.Headers['X-ServiceType'] = 'Ucc'
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'active-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json $Body).CmdletInput.CmdletName -match '^(Get|New|Set|Remove)-RetentionPolicy(Tag)?$') {
                $WebSession.Headers.psbase.Keys | Should -Not -Contain 'x-servicetype'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        $writeArgs = switch ($Verb) {
            'New' { $Fields + $CreateFields + @{ Name = 'Pilot' } }
            'Set' { $Fields + @{ Identity = 'Pilot' } }
            'Remove' { @{ Identity = 'Pilot' } }
        }
        $assignedId = 'afacfaa2-31f5-425e-bc8e-f91e1bfde510'
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:exchangeRetentionConnection.Session
            $script:purviewPortalConnection = $script:exchangeRetentionConnection.Connection
            $script:purviewPortalHeaders = $script:exchangeRetentionConnection.Headers
            $script:purviewDisconnectEpoch = $script:exchangeRetentionConnection.Epoch
            $script:purviewConnectionRevision = $script:exchangeRetentionConnection.Revision
            Remove-Variable exchangeRetentionConnection -Scope Script
        }
    }

    It '<Command> sends the exact Exchange Admin wire contract' -ForEach $operations {
        $expected = $writeArgs.Clone()
        if ($Verb -ne 'Remove') {
            $writeArgs.AdditionalParameters = @{ Keys = 'extra'; OtherOption = @{ Enabled = $false } }
            $expected += $writeArgs.AdditionalParameters
        }
        if ($Verb -eq 'Remove') {
            $expected.Confirm = $false
        }

        @(& $Command @writeArgs -TenantId 'target-tenant' -Confirm:$false).Count | Should -Be 0

        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['X-ServiceType'] | Should -BeExactly 'Ucc'
        }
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
            $Headers['x-tid'] -eq 'target-tenant' -and -not $Headers.ContainsKey('x-servicetype') -and
            $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq "datalifecyclemanagementexchange${Route}@datagovernance" -and
            $Headers.Referer -eq "https://purview.microsoft.com/datalifecyclemanagement/exchange/$Route"
        }
    }

    It 'continues to send the explicit Ucc service type on Ucc Admin requests' {
        Get-PurviewSupervisoryReviewPolicy

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq 'Get-SupervisoryReviewPolicyV2' -and
            $Headers['x-servicetype'] -ceq 'Ucc'
        }
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['X-ServiceType'] | Should -BeExactly 'Ucc'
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
        $reserved = @('Confirm', 'TenantId', 'Identity', 'Name', 'AdditionalHeaders') + $Fields.psbase.Keys + $CreateFields.psbase.Keys | Where-Object { $_ -ne 'Type' -or $Verb -eq 'New' }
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
        $record = @{ Name = 'Pilot'; Identity = 'Display identity'; ExchangeObjectId = $assignedId; Keys = 'shadow' }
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
        $envelope = @{ Value = @(@{ Name = 'Pilot' }); ExchangeObjectId = $null; Keys = 'shadow' }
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

    It '<Command> bounds lookup retries and rejects conflicting assigned IDs' -ForEach $readbacks {
        $getter = "Get-Purview$Resource"
        $ack = @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
            Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; ExchangeObjectId = $assignedId }) } -Compress
        }
        Mock Invoke-WebRequest { $ack } -ModuleName PurviewInternals
        Mock $getter {
            @{ value = @(@{ Name = 'Pilot'; ExchangeObjectId = 'conflicting-id' }) }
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

    It '<Command> dispatches distinct opaque IDs for records sharing a name and identity' -ForEach $targeted {
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }
        @(
            @{ Name = 'Pilot'; Identity = 'Pilot'; ExchangeObjectId = 'opaque-23' }
            @{ Name = 'Pilot'; Identity = 'Pilot'; ExchangeObjectId = 'opaque-24' }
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
        $resourceRecord = @{ Name = 'Pilot'; ExchangeObjectId = 'opaque-23' }
        $acknowledgement = if ($Evidence -eq 'readback only') { @{} } else { $resourceRecord }
        $reply = ConvertTo-Json -InputObject @{ value = @($acknowledgement) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals
        Mock "Get-Purview$Resource" { @{ value = @($resourceRecord) } } -ModuleName PurviewInternals

        (& $Command @Fields -Identity 'opaque-23' -PassThru -Confirm:$false).Name | Should -Be 'Pilot'
        { & $Command @Fields -Name 'opaque-23' -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
    }

    It '<Command> uses its Exchange getter for verified readback' -ForEach $readbacks {
        Mock Invoke-WebRequest {
            $WebSession.Headers.psbase.Keys | Should -Not -Contain 'x-servicetype'
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"Pilot","ExchangeObjectId":"afacfaa2-31f5-425e-bc8e-f91e1bfde510"}]}'
            }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote"
        }

        (& $Command @writeArgs -TenantId 'target-tenant' -PassThru -Confirm:$false).ExchangeObjectId | Should -Be $assignedId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote" -and
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/target-tenant/InvokeCommand' -and
            -not $Headers.ContainsKey('x-servicetype') -and
            $Headers['x-clientpage'] -eq "datalifecyclemanagementexchange${Route}@datagovernance" -and
            $Headers.Referer -eq "https://purview.microsoft.com/datalifecyclemanagement/exchange/$Route"
        }
    }

    It '<Command> checks the requested opaque identity when the response has no Name' -ForEach @(
        foreach ($update in $updates) {
            $update + @{ ReturnedId = 'opaque-23'; MatchesTarget = $true }
            $update + @{ ReturnedId = 'opaque-24'; MatchesTarget = $false }
        }
    ) {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ ExchangeObjectId = $ReturnedId }) } -Compress
            }
        } -ModuleName PurviewInternals

        if ($MatchesTarget) {
            (& $Command @Fields -Identity 'opaque-23' -PassThru -Confirm:$false).ExchangeObjectId | Should -BeExactly 'opaque-23'
        }
        else {
            { & $Command @Fields -Identity 'opaque-23' -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        }
        $expectedReads = if ($MatchesTarget) { 1 } else { 3 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $expectedReads -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote"
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json $Body).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -eq 'opaque-23'
        }
    }

    It '<Command> rejects an array-valued Name as opaque identity evidence' -ForEach $updates {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":["Other","opaque-23"],"ExchangeObjectId":"opaque-24"}]}'
            }
        } -ModuleName PurviewInternals

        { & $Command @Fields -Identity 'opaque-23' -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote"
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> verifies a GUID-shaped canonical Name with a distinct assigned GUID' -ForEach $updates {
        $canonicalName = '11111111-1111-1111-1111-111111111111'
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @(@{ Name = $canonicalName; ExchangeObjectId = $assignedId }) } -Compress
            }
        } -ModuleName PurviewInternals

        $record = & $Command @Fields -Name $canonicalName -PassThru -Confirm:$false
        $record.Name | Should -BeExactly $canonicalName
        $record.ExchangeObjectId | Should -BeExactly $assignedId
        { & $Command @Fields -Identity $canonicalName -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
    }

    It '<Command> rejects a blank retention policy tag link' -ForEach $readbacks.Where({ $_.Resource -eq 'ExchangeRetentionPolicy' }) {
        $writeArgs.RetentionPolicyTagLinks = @('Valid tag', '  ')
        { & $Command @writeArgs -Confirm:$false } | Should -Throw '*tag links must be nonblank*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Getter> omits null entries for <Shape>' -ForEach @(
        foreach ($getter in $getters) {
            $getter + @{ Shape = 'null value'; Reply = '{"value":null}'; Expected = 0 }
            $getter + @{ Shape = 'empty value'; Reply = '{"value":[]}'; Expected = 0 }
            $getter + @{ Shape = 'mixed value'; Reply = '{"value":[null,{"Name":"Pilot"},null]}'; Expected = 1 }
            $getter + @{ Shape = 'native ResultData'; Reply = '{"ResultData":[null,{"Name":"Pilot"}]}'; Expected = 1 }
            $getter + @{
                Shape = 'encoded ResultData'; Expected = 1
                Reply = ConvertTo-Json -InputObject @{ ResultData = '[null,{"Name":"Pilot"}]' } -Compress
            }
        }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Reply }
        } -ModuleName PurviewInternals
        @(& $Getter).Count | Should -Be $Expected
    }

    It '<Command> aborts a getter pipeline on <Shape> before any write' -ForEach @(
        # Every Set/Remove pipeline must stop before writing the valid first row.
        foreach ($operation in $targeted) {
            $operation + @{ Shape = 'ambiguous native record'; Reply = '{"value":[{"Name":"A"},{"Keys":"shadow","Identity":"outer","ResultData":[{"Name":"B"}]}]}'; Pattern = '*Ambiguous*' }
            $operation + @{ Shape = 'identityless member'; Reply = '{"value":[{"Name":"A"},{"Keys":"shadow"}]}'; Pattern = '*without an identity*' }
        }
        # Both getters buffer Get-PurviewComplianceAdminRecord with the same identity field.
        # Exercise the other wire formats once through a full getter-to-setter pipeline.
        $operation = $targeted.Where({ $_.Command -eq 'Set-PurviewExchangeRetentionPolicy' })[0]
        $operation + @{ Shape = 'dual envelopes'; Reply = '{"value":[{"Name":"A"}],"ResultData":[{"Name":"B"}]}'; Pattern = '*Ambiguous*' }
        $operation + @{
            Shape = 'ambiguous encoded record'; Pattern = '*Ambiguous*'
            Reply = ConvertTo-Json -InputObject @{ ResultData = '[{"Name":"A"},{"Identity":"outer","value":[{"Name":"B"}]}]' } -Compress
        }
        $operation + @{ Shape = 'duplicate HTTP JSON key'; Reply = '{"value":[{"Name":"A"},{"Name":"private-marker","Name":"B"}]}'; Pattern = '*InvokeCommand request failed*' }
        $operation + @{
            Shape = 'duplicate encoded JSON key'; Pattern = '*could not be decoded*'
            Reply = ConvertTo-Json -InputObject @{ value = '[{"Name":"A"},{"Name":"private-marker","Name":"B"}]' } -Compress
        }
        $operation + @{ Shape = 'scalar member'; Reply = '{"value":[{"Name":"A"},42]}'; Pattern = '*must contain individual records*' }
        $operation + @{ Shape = 'nested native envelope'; Reply = '{"value":[{"Name":"A"},{"ResultData":[{"Name":"B"}]}]}'; Pattern = '*nested envelopes*' }
        $operation + @{
            Shape = 'nested encoded envelope'; Pattern = '*nested envelopes*'
            Reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'A' }, @{ ResultData = '[{"Name":"B"}]' }) } -Compress
        }
        $operation + @{ Shape = 'nested native array'; Reply = '{"value":[{"Name":"A"},[{"Name":"B"}]]}'; Pattern = '*nested collections*' }
        $operation + @{
            Shape = 'nested encoded array'; Pattern = '*nested collections*'
            Reply = ConvertTo-Json -InputObject @{ ResultData = @(@{ Name = 'A' }, '[{"Name":"B"}]') } -Compress
        }
        $operation + @{ Shape = 'identity and null envelope'; Reply = '{"value":[{"Name":"A"},{"Name":"Outer","value":null}]}'; Pattern = '*Ambiguous*' }
        $operation + @{ Shape = 'nested API error'; Reply = '{"value":[{"Name":"A"},{"ErrorData":{"ErrorMessage":"private-marker"}}]}'; Pattern = '*Purview reported that Get-*failed*' }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote" }
        $updateArgs = if ($Verb -eq 'Set') { $Fields.Clone() } else { @{} }

        Assert-RedactedAdminFailure -ExpectedMessage $Pattern -Like -Marker 'private-marker' -Action {
            & "Get-Purview$Resource" | & $Command @updateArgs -Confirm:$false
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq "Get-$Remote"
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json $Body).CmdletInput.CmdletName -eq $Backend
        }
    }
}

Describe 'Role group null role identifiers' {
    It 'reports zero roles when identifiers are <Shape>' -ForEach @(
        @{ Shape = 'missing'; Fixture = @{ DisplayName = 'Missing' } }
        @{ Shape = 'null'; Fixture = @{ DisplayName = 'Null'; RBACRoleIdentifiers = $null } }
        @{ Shape = 'all null'; Fixture = @{ DisplayName = 'All null'; RBACRoleIdentifiers = @($null, $null) } }
    ) {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute { [pscustomobject]$Fixture } -ModuleName PurviewInternals
        $roleGroup = Get-PurviewRoleGroup
        $roleGroup.DisplayName | Should -Be $Fixture.DisplayName
        $roleGroup.RoleCount | Should -Be 0
        $roleGroup.RoleNames | Should -BeNullOrEmpty
        $roleGroup.RoleIds | Should -BeNullOrEmpty
    }
}
