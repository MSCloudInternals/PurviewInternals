[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery data and shares setup variables with tests.')]
param()

Describe 'Compliance case and search action Admin commands' {
    BeforeDiscovery {
        $cases = @(
            @{ Verb = 'New'; Resource = 'ComplianceCase'; Fields = @{ Name = 'Pilot'; Description = ''; CaseType = 'Advanced'; ExternalId = 'case-ref' }; Pass = $true }
            @{ Verb = 'Set'; Resource = 'ComplianceCase'; Fields = @{ Description = ''; ExternalId = 'new-ref' }; Pass = $true }
            @{ Verb = 'Close'; Resource = 'ComplianceCase'; Fields = @{}; Pass = $true }
            @{ Verb = 'Remove'; Resource = 'ComplianceCase'; Fields = @{}; Pass = $false }
            @{ Verb = 'New'; Resource = 'ComplianceSearchAction'; Fields = @{ SearchName = 'Pilot'; Action = 'Preview' }; Pass = $true }
            @{ Verb = 'Remove'; Resource = 'ComplianceSearchAction'; Fields = @{}; Pass = $false }
        )
        foreach ($row in $cases) {
            $row.Command = "$($row.Verb)-Purview$($row.Resource)"
            $row.Backend = "$($row.Verb)-$($row.Resource)"
            $row.Getter = "Get-Purview$($row.Resource)"
            $row.Read = "Get-$($row.Resource)"
            $row.IdField = if ($row.Resource -eq 'ComplianceCase') { 'CaseId' } else { 'ActionId' }
        }
        $targeted = $cases.Where({ $_.Verb -ne 'New' })
        $readbacks = $cases.Where({ $_.Pass })
        $invalidActions = @(@{ Kind = 'Preview' }, @{ Kind = 'Export' })
        $reserved = @(
            foreach ($row in $cases.Where({ $_.Verb -in 'New', 'Set' })) {
                $names = switch ($row.Command) {
                    'New-PurviewComplianceCase' { 'Name', 'Description', 'CaseType', 'ExternalId' }
                    'Set-PurviewComplianceCase' { 'Name', 'Description', 'ExternalId' }
                    'New-PurviewComplianceSearchAction' { 'SearchName', 'Action', 'Preview', 'Export', 'Purge', 'PurgeType', 'Format', 'Scope' }
                }
                foreach ($name in ($names + @('Identity', 'InputObject', 'Confirm'))) {
                    $row + @{ Reserved = $name }
                }
            }
        )
    }
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:wave7aOriginalConnection = @{
                Session = $script:purviewPortalSession; Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders; Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'offline%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'offline-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        $reply = '{"value":[]}'
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals

        $arguments = if ($Fields) { $Fields.Clone() } else { @{} }
        if ($Verb -and $Verb -ne 'New') { $arguments.Identity = 'Pilot' }
        $guid = '11111111-1111-1111-1111-111111111111'
        $otherGuid = '22222222-2222-2222-2222-222222222222'
        $canonicalName = if ($Resource -eq 'ComplianceSearchAction') { 'Pilot_Preview' } else { 'Pilot' }
        $readRecord = @{ Name = $canonicalName; Guid = $guid }
        if ($Resource -eq 'ComplianceSearchAction') {
            $readRecord.SearchName = 'Pilot'
            $readRecord.Action = 'Preview'
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave7aOriginalConnection.Session
            $script:purviewPortalConnection = $script:wave7aOriginalConnection.Connection
            $script:purviewPortalHeaders = $script:wave7aOriginalConnection.Headers
            $script:purviewDisconnectEpoch = $script:wave7aOriginalConnection.Epoch
            $script:purviewConnectionRevision = $script:wave7aOriginalConnection.Revision
            Remove-Variable wave7aOriginalConnection -Scope Script
        }
    }

    It '<Command> sends the right Ucc command and wire parameters' -ForEach $cases {
        $expected = $arguments.Clone()
        if ($Verb -in 'Close', 'Remove') { $expected.Confirm = $false }
        if ($Verb -eq 'New' -and $Resource -eq 'ComplianceSearchAction') {
            $expected.Remove('Action')
            $expected.Preview = $true
        }
        if ($Verb -in 'New', 'Set') {
            $extras = @{ PilotFlag = $true }
            $arguments.AdditionalParameters = $extras
            $expected.PilotFlag = $true
        }
        & $Command @arguments -TenantId 'override' -Confirm:$false | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Backend -and $sent.Parameters.Count -eq $expected.Count -and
                @($expected.psbase.Keys.Where({ $sent.Parameters[$_] -cne $expected[$_] })).Count -eq 0 -and
                $Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/override/InvokeCommand' -and
                $Headers['x-tid'] -eq 'override' -and $Headers['x-servicetype'] -eq 'Ucc' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq 'ediscovery@scc' -and
                $Headers['Referer'] -eq 'https://purview.microsoft.com/ediscovery'
        }
    }

    It 'maps <Kind> to a boolean switch with its exact wire casing' -ForEach @(
        @{ Kind = 'Preview'; Options = @{}; OptionalWireFields = @{} }
        @{ Kind = 'Export'; Options = @{ Format = 'FxStream'; Scope = 'IndexedItemsOnly' }; OptionalWireFields = @{ Format = 'FxStream'; Scope = 'IndexedItemsOnly' } }
        @{ Kind = 'Purge'; Options = @{ PurgeType = 'HardDelete' }; OptionalWireFields = @{ PurgeType = 'HardDelete' } }
    ) {
        New-PurviewComplianceSearchAction -SearchName Pilot -Action $Kind.ToLowerInvariant() @Options -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput.Parameters
            $sent.Keys -ccontains $Kind -and $sent[$Kind] -is [bool] -and $sent[$Kind] -and
                $sent.SearchName -ceq 'Pilot' -and $sent.Count -eq ($OptionalWireFields.Count + 2) -and
                @($OptionalWireFields.Keys.Where({ $sent[$_] -cne $OptionalWireFields[$_] })).Count -eq 0
        }
    }

    It 'rejects PurgeType for <Kind>' -ForEach $invalidActions {
        { New-PurviewComplianceSearchAction -SearchName Pilot -Action $Kind -PurgeType SoftDelete -Confirm:$false } |
            Should -Throw '*only allowed with -Action Purge*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> reserves <Reserved> in AdditionalParameters' -ForEach $reserved {
        { & $Command @arguments -AdditionalParameters @{ $Reserved.ToLowerInvariant() = $true } -Confirm:$false } |
            Should -Throw '*reserved parameter name*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects a case update without changes' {
        { Set-PurviewComplianceCase -Identity Pilot -AdditionalParameters @{} -PassThru } | Should -Throw '*at least one update*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> suppresses dispatch and readback with WhatIf' -ForEach $cases {
        if ($Pass) { $arguments.PassThru = $true }
        & $Command @arguments -WhatIf | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> prefers the stable resource GUID from the getter and accepts a piped identity string' -ForEach $targeted {
        $record = @{ Name = $canonicalName; Identity = 'friendly-alias'; $IdField = $guid }
        $reply = ConvertTo-Json -InputObject @{ ResultData = @($record) } -Compress
        & $Getter -Identity $guid | & $Command @Fields -Confirm:$false
        'Pilot' | & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        foreach ($identity in $guid, 'Pilot') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -ceq $identity
            }
        }
    }

    It '<Command> reads a dictionary with a shadowed Keys property' -ForEach $targeted {
        @{ Keys = 'shadow'; Name = 'Pilot'; Identity = 'friendly'; ExchangeObjectId = $guid } |
            & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -eq $guid
        }
    }

    It '<Command> resolves a single mixed-case JSON envelope' -ForEach $targeted {
        [pscustomobject]@{ reSULtDaTA = ('[{{"ExchangeObjectId":"{0}","Name":"Pilot"}}]' -f $guid) } |
            & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -eq $guid
        }
    }

    It '<Command> rejects ambiguous native and encoded pipeline envelopes' -ForEach $targeted {
        $records = @(@{ Name = 'Pilot' })
        $jsonRecords = '[{"Name":"Pilot"}]'
        foreach ($record in @(
            @{ Keys = 'shadow'; vAlUE = $records; ExchangeObjectId = $guid }
            [pscustomobject]@{ rESuLtDaTa = $jsonRecords; ExchangeObjectId = $guid }
            @{ VaLuE = $records; rESuLtDaTa = $records }
            [pscustomobject]@{ VaLuE = $jsonRecords; rESuLtDaTa = $jsonRecords }
            @{ $IdField = $guid; vAlUE = $jsonRecords }
        )) {
            { $record | & $Command @Fields -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> detects active tenant drift even with an explicit TenantId' -ForEach $cases {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'changed-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        if ($Pass) { $arguments.PassThru = $true }
        { & $Command @arguments -TenantId 'override' -Confirm:$false } |
            Should -Throw '*active Purview portal connection changed*request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> redacts nested Admin API errors' -ForEach $cases {
        $reply = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"Message\":\"private-service-detail\"}}]}]"}'
        $caughtError = { & $Command @arguments -Confirm:$false } |
            Should -Throw "Purview reported that $Backend failed." -PassThru
        ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> returns a getter-verified record using the explicit tenant' -ForEach $readbacks {
        $reply = ConvertTo-Json -InputObject @{ Value = @(@{ Guid = $guid; Name = $canonicalName }) } -Compress
        $readbackReply = ConvertTo-Json -InputObject @{ ResultData = @($readRecord) } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        $result = & $Command @arguments -PassThru -TenantId 'override' -Confirm:$false
        $result.Name | Should -BeExactly $canonicalName
        $result.Guid | Should -BeExactly $guid
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read -and $Headers['x-tid'] -eq 'override'
        }
    }

    It '<Command> caps readback at three attempts' -ForEach $readbacks {
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> rejects duplicate readback candidates immediately' -ForEach $readbacks {
        $readbackReply = ConvertTo-Json -InputObject @($readRecord, $readRecord) -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> redacts a nested readback error' -ForEach $readbacks {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"ResultData":"[{\"ErrorMessage\":\"private-service-detail\"}]"}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        $caughtError = { & $Command @arguments -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*' -PassThru
        ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Getter> rejects a mixed resource-ID envelope before <Command> can dispatch' -ForEach $targeted {
        $reply = ConvertTo-Json -InputObject @{ $IdField = $guid; vAlUE = '[{"Name":"Pilot"}]' } -Compress
        { & $Getter | & $Command @Fields -Confirm:$false } | Should -Throw '*Ambiguous compliance response*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects a contradictory write name before readback' -ForEach $readbacks {
        $reply = '{"Name":"Other"}'
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects a contradictory readback <Conflict>' -ForEach @(
        foreach ($row in $readbacks) {
            $row + @{ Conflict = 'Name' }
            $row + @{ Conflict = 'Guid' }
            if ($row.Resource -eq 'ComplianceSearchAction') {
                $row + @{ Conflict = 'SearchName' }
                $row + @{ Conflict = 'Action' }
                $row + @{ Conflict = 'ActionType' }
            }
        }
    ) {
        $reply = ConvertTo-Json -InputObject @{ Name = $canonicalName; Guid = $guid } -Compress
        $readRecord[$Conflict] = if ($Conflict -eq 'Guid') { $otherGuid } else { 'Other' }
        $readbackReply = ConvertTo-Json -InputObject $readRecord -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It 'rejects a write acknowledgement with conflicting <Field>' -ForEach @(
        @{ Field = 'SearchName' }, @{ Field = 'Action' }, @{ Field = 'ActionType' }
    ) {
        $reply = ConvertTo-Json -InputObject @{ $Field = 'Other'; Name = 'Pilot_Preview'; Guid = $guid } -Compress
        { New-PurviewComplianceSearchAction -SearchName Pilot -Action Preview -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'binds the requested action and checks an opaque write identity against <Shape>' -ForEach @(
        @{ Shape = 'the canonical name'; Identity = 'Pilot_Preview'; Matches = $true }
        @{ Shape = 'a stale identity'; Identity = 'previous-action'; Matches = $false }
    ) {
        $reply = ConvertTo-Json -InputObject @{ Identity = $Identity; ActionType = 'preview'; SearchName = ' ' } -Compress
        Mock Get-PurviewComplianceSearchAction -ModuleName PurviewInternals {
            [pscustomobject]@{ Name = 'Pilot_Preview'; ActionType = 'Preview'; SearchName = 'Pilot' }
        } -ParameterFilter { $SearchName -ceq 'Pilot' -and $Action -ceq 'Preview' -and $TenantId -ceq 'override' }
        $create = { New-PurviewComplianceSearchAction -SearchName Pilot -Action preview -TenantId override -PassThru -Confirm:$false }
        if ($Matches) {
            (& $create).Name | Should -BeExactly 'Pilot_Preview'
        }
        else {
            $create | Should -Throw '*could not confirm a unique record*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Get-PurviewComplianceSearchAction -ModuleName PurviewInternals -Exactly -Times $(if ($Matches) { 1 } else { 3 })
    }

    It 'requires the assigned action GUID even when the textual identity matches (<Shape>)' -ForEach @(
        @{ Shape = 'different GUID in another field'; Corroborates = $false; IdFields = @{ ActionId = '22222222-2222-2222-2222-222222222222' } }
        @{ Shape = 'missing GUID'; Corroborates = $false; IdFields = @{} }
        @{ Shape = 'matching GUID in another field'; Corroborates = $true; IdFields = @{ ActionId = '11111111-1111-1111-1111-111111111111' } }
        @{ Shape = 'matching alternate GUID with conflicting same-field GUID'; Corroborates = $false
            IdFields = @{ ActionId = '11111111-1111-1111-1111-111111111111'; Guid = '22222222-2222-2222-2222-222222222222' } }
    ) {
        $reply = ConvertTo-Json -InputObject @{ Name = 'Pilot_Preview'; Identity = 'Pilot_Preview'; Guid = $guid } -Compress
        $readbackReply = ConvertTo-Json -InputObject ($IdFields + @{ Name = 'Pilot_Preview'; SearchName = 'Pilot'; Action = 'Preview' }) -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-ComplianceSearchAction' }
        if ($Corroborates) {
            (New-PurviewComplianceSearchAction -SearchName Pilot -Action Preview -PassThru -Confirm:$false).ActionId | Should -Be $guid
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        }
        else {
            { New-PurviewComplianceSearchAction -SearchName Pilot -Action Preview -PassThru -Confirm:$false } |
                Should -Throw '*could not confirm a unique record*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        }
    }

    It '<Command> rejects contradictory <EvidenceField> on create readback' -ForEach @(
        foreach ($row in $readbacks.Where({ $_.Verb -eq 'New' })) {
            $row + @{ EvidenceField = 'ImmutableIdentity'; Acknowledged = '11111111-1111-1111-1111-111111111111'; Conflicting = '22222222-2222-2222-2222-222222222222' }
            $row + @{ EvidenceField = $row.IdField; Acknowledged = 'resource-a'; Conflicting = 'resource-b' }
        }
    ) {
        $reply = ConvertTo-Json -InputObject @{ Name = $canonicalName; $EvidenceField = $Acknowledged } -Compress
        $readRecord.Remove('Guid')
        $readRecord[$EvidenceField] = $Conflicting
        $readbackReply = ConvertTo-Json -InputObject $readRecord -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> verifies a matching ImmutableIdentity through the case getter pipeline' -ForEach $readbacks.Where({ $_.Verb -in 'Set', 'Close' }) {
        $reply = ConvertTo-Json -InputObject @{ Name = 'Pilot'; ImmutableIdentity = $guid } -Compress
        $result = Get-PurviewComplianceCase -Identity $guid | & $Command @Fields -PassThru -Confirm:$false
        $result.ImmutableIdentity | Should -BeExactly $guid
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $sent.CmdletName -eq $Backend -and $sent.Parameters.Identity -ceq $guid
        }
    }

    It 'uses a returned action <Evidence> to choose between actions with the same search and type' -ForEach @(
        @{ Evidence = 'Identity' }, @{ Evidence = 'Guid' }, @{ Evidence = 'Name' }, @{ Evidence = 'IdentityGuid' }
    ) {
        $match = @{ SearchName = 'PILOT'; ActionType = 'preview'; Name = 'Pilot_Preview' }
        $other = $match.Clone()
        $writeRecord = switch ($Evidence) {
            'Identity' { $match.Identity = 'assigned-action'; @{ Identity = $match.Identity } }
            'Guid' { $match.Guid = $guid; @{ Guid = $guid } }
            'IdentityGuid' { $match.Guid = $guid; @{ Identity = $guid } }
            'Name' { $other.Name = 'Other_Preview'; @{ Name = $match.Name } }
        }
        $reply = ConvertTo-Json -InputObject $writeRecord -Compress
        $readbackReply = ConvertTo-Json -InputObject @($match, $other) -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-ComplianceSearchAction' }
        $result = New-PurviewComplianceSearchAction -SearchName Pilot -Action Preview -PassThru -Confirm:$false
        $result.Name | Should -BeExactly $match.Name
        $result.Identity | Should -Be $match.Identity
        $result.Guid | Should -Be $match.Guid
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }
}
