[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery variables as test data.')]
param()

Describe 'Wave 14A mail-flow compliance and case hold rules' {
    BeforeDiscovery {
        $exchangeGetters = @(
            @{ Resource = 'TransportRule'; Path = '/mailflow/rules'; Page = 'MailFlowRules'
                Filters = @{ Identity = 'rule-1'; Name = 'pilot'; State = 'enabled'; Mode = 'enforce' }
                Record = @{ RuleId = 'Rule-1'; Name = 'Pilot'; State = 'Enabled'; Mode = 'Enforce' }
            }
            @{ Resource = 'OrganizationConfig'; Path = '/settings'; Page = 'Settings'
                Filters = @{}; Record = @{ OrganizationId = 'tenant-1'; AuditDisabled = $false }
            }
            @{ Resource = 'AcceptedDomain'; Path = '/mailflow/accepteddomains'; Page = 'AcceptedDomains'
                Filters = @{ Identity = 'pilot'; Name = 'pilot'; DomainName = 'example.com' }
                Record = @{ Name = 'Pilot'; DomainName = 'Example.com' }
            }
            @{ Resource = 'RemoteDomain'; Path = '/mailflow/remotedomains'; Page = 'RemoteDomains'
                Filters = @{ Identity = 'pilot'; Name = 'pilot'; DomainName = 'example.com' }
                Record = @{ Name = 'Pilot'; DomainName = 'Example.com' }
            }
            @{ Resource = 'InboundConnector'; Path = '/mailflow/connectors'; Page = 'Connectors'
                Filters = @{ Identity = 'connector-1'; Name = 'pilot' }
                Record = @{ Identity = 'Connector-1'; Name = 'Pilot' }
            }
            @{ Resource = 'OutboundConnector'; Path = '/mailflow/connectors'; Page = 'Connectors'
                Filters = @{ Identity = 'connector-1'; Name = 'pilot' }
                Record = @{ Identity = 'Connector-1'; Name = 'Pilot' }
            }
        )
        $writes = @(
            @{ Verb = 'New'; Arguments = @{ Name = 'Pilot'; Policy = 'Owner'; ContentMatchQuery = 'subject:Pilot'; Disabled = $false } }
            @{ Verb = 'Set'; Arguments = @{ Name = 'Pilot'; ContentMatchQuery = ''; Disabled = $false } }
            @{ Verb = 'Remove'; Arguments = @{ Name = 'Pilot' } }
        )
        $pipelineWrites = @(
            @{ Verb = 'Set'; Arguments = @{ Disabled = $false } }
            @{ Verb = 'Remove'; Arguments = @{} }
        )
    }

    BeforeEach {
        $fixture = @{
            WriteReply = '{"value":[]}'
            ReadReplies = [System.Collections.Generic.Queue[string]]::new()
            DefaultRead = '[]'
            DriftCommand = ''
            Connection = [pscustomobject]@{ TenantId = 'active-tenant' }
            Requests = [System.Collections.Generic.List[object]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:wave14Connection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Headers['X-ServiceType'] = 'inherited-session'
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-token', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = $Connection
            $script:purviewPortalHeaders = @{ 'X-ServiceType' = 'inherited-portal' }
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            $inputCommand = ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            $fixture.Requests.Add(@{
                    Command = $inputCommand.CmdletName
                    Parameters = $inputCommand.Parameters
                    Uri = $Uri
                    Method = $Method
                    Page = $Headers['x-clientpage']
                    Referer = $Headers.Referer
                    ServiceType = $Headers['x-servicetype']
                    SessionServiceType = $WebSession.Headers['x-servicetype']
                })
            if ($inputCommand.CmdletName -eq $fixture.DriftCommand) {
                $fixture.Connection.TenantId = 'changed-tenant'
            }
            $content = if ($inputCommand.CmdletName -notlike 'Get-*') { $fixture.WriteReply }
            elseif ($fixture.ReadReplies.Count) { $fixture.ReadReplies.Dequeue() }
            else { $fixture.DefaultRead }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave14Connection.Session
            $script:purviewPortalConnection = $script:wave14Connection.Connection
            $script:purviewPortalHeaders = $script:wave14Connection.Headers
            Remove-Variable wave14Connection -Scope Script
        }
    }

    It '<Resource> uses the Exchange route, strips inherited service types and matches scalar strings exactly' -ForEach $exchangeGetters {
        $command = "Get-Purview$Resource"
        $records = @($Record)
        foreach ($filter in $Filters.Keys) {
            $field = if ($filter -eq 'Identity' -and $Record.ContainsKey('RuleId')) { 'RuleId' }
            elseif ($filter -eq 'Identity' -and -not $Record.ContainsKey('Identity')) { 'Name' }
            else { $filter }
            $records += $Record.Clone()
            $records[-1][$field] = @($Record[$field])
        }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = $records } -Depth 5 -Compress
        if ($Resource -in 'TransportRule', 'InboundConnector', 'OutboundConnector', 'RemoteDomain', 'AcceptedDomain') {
            # These getters feed writes. Reject malformed identities before filtering.
            { & $command @Filters } | Should -Throw
            $fixture.Requests.Clear()
            $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($Record) } -Compress
        }
        @(& $command @Filters -TenantId 'selected-tenant').Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly "Get-$Resource"
        $request.Method | Should -Be 'Post'
        $request.Uri.AbsolutePath | Should -BeExactly '/apiproxy/admin/Beta/selected-tenant/InvokeCommand'
        $request.Referer | Should -Match ([regex]::Escape($Path) + '$')
        $request.Page | Should -BeExactly $Page
        $request.ServiceType | Should -BeNullOrEmpty
        $request.SessionServiceType | Should -BeNullOrEmpty
        $request.Parameters.Count | Should -Be 0

        foreach ($filter in $Filters.Keys) {
            $wildcard = $Filters.Clone()
            $wildcard[$filter] = '*'
            @(& $command @wildcard).Count | Should -Be 0
        }
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['x-servicetype'] | Should -BeExactly 'inherited-session'
        }
    }

    It '<Resource> preserves Raw arrays and rejects Raw with each filter before dispatch' -ForEach $exchangeGetters {
        $command = "Get-Purview$Resource"
        foreach ($filter in $Filters.Keys) {
            $argument = @{ $filter = $Filters[$filter] }
            { & $command @argument -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        $fixture.Requests.Count | Should -Be 0
        $empty = & $command -Raw
        ($empty -is [array]) | Should -BeTrue
        $empty.Count | Should -Be 0
        $fixture.DefaultRead = ConvertTo-Json -InputObject @($Record) -Compress
        $single = & $command -Raw
        ($single -is [array]) | Should -BeTrue
        $single.Count | Should -Be 1
    }

    It '<Resource> rejects malformed and nested error responses in both output modes' -ForEach $exchangeGetters {
        $command = "Get-Purview$Resource"
        $valid = ConvertTo-Json -InputObject $Record -Compress
        foreach ($response in @(
                '{"value":"fixture-private"}'
                '{"Unrelated":"fixture-private"}'
                '{"ResultData":"[1,2]"}'
                '{"value":[],"ResultData":[]}'
                '{"value":[],"value":[{"Name":"fixture-private"}]}'
                ('{"value":[' + $valid + ',14]}')
                ('{"value":[' + $valid + ',{"error":{"innererror":{"message":"fixture-private"}}}]}')
                (ConvertTo-Json -Compress -InputObject @{ ResultData = '[{"ErrorData":{"Details":[{"Message":"fixture-private"}]}}]' })
            )) {
            $fixture.DefaultRead = $response
            foreach ($raw in $false, $true) {
                $failure = { & $command -Raw:$raw } | Should -Throw -PassThru
                $failure.Exception.Message | Should -Not -Match 'fixture-private'
            }
        }
    }

    It '<Verb> honors WhatIf and sends typed values to Ucc' -ForEach $writes {
        $command = "$Verb-PurviewCaseHoldRule"
        & $command @Arguments -WhatIf
        $fixture.Requests.Count | Should -Be 0
        @(& $command @Arguments -TenantId 'selected-tenant' -Confirm:$false).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly "$Verb-CaseHoldRule"
        $request.ServiceType | Should -BeExactly 'Ucc'
        $request.Referer | Should -Match '/ediscovery$'
        $request.Page | Should -BeExactly 'eDiscovery'
        $request.Uri.AbsolutePath | Should -BeExactly '/apiproxy/admin/Beta/selected-tenant/InvokeCommand'
        if ($Verb -eq 'New') {
            $request.Parameters.Policy | Should -BeExactly 'Owner'
            $request.Parameters.Name | Should -BeExactly 'Pilot'
            $request.Parameters.ContentMatchQuery | Should -BeExactly 'subject:Pilot'
        }
        else {
            $request.Parameters.Identity | Should -BeExactly 'Pilot'
            if ($Verb -eq 'Remove') {
                $request.Parameters.Confirm | Should -BeFalse
            }
            else {
                $request.Parameters.ContentMatchQuery | Should -BeExactly ''
            }
        }
        if ($Verb -in 'New', 'Set') {
            $request.Parameters.Disabled | Should -BeOfType ([bool])
            $request.Parameters.Disabled | Should -BeFalse
        }
    }

    It 'rejects invalid parent and mutation parameters before dispatch' {
        { New-PurviewCaseHoldRule -Name Pilot -Policy '00000000-0000-0000-0000-000000000000' } | Should -Throw '*valid parent policy*'
        { New-PurviewCaseHoldRule -Name Pilot -Policy Owner -AdditionalParameters @{ PolicyGuid = 'other' } } | Should -Throw '*reserved*'
        { Set-PurviewCaseHoldRule -Identity Pilot } | Should -Throw '*at least one update*'
        foreach ($alias in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName', 'RuleId') {
            { Set-PurviewCaseHoldRule -Identity Pilot -AdditionalParameters @{ $alias = 'other' } } | Should -Throw '*reserved*'
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It 'pipes valid getter records into <Verb> using the rule identity' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        $fixture.DefaultRead = '{"ResultData":"[{\"Name\":\"Pilot\",\"RuleId\":\"r1\",\"Policy\":\"Owner\",\"PolicyId\":\"p1\"}]"}'
        Get-PurviewCaseHoldRule -Policy Owner | & $command @Arguments -Confirm:$false
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly 'r1'
    }

    It '<Verb> rejects conflicting ownership and ambiguous or encoded input before dispatch' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        $valid = @{ Name = 'Pilot'; RuleId = 'r1'; Policy = 'Owner' }
        foreach ($invalid in @(
                ($valid + @{ PolicyName = 'other' })
                ($valid + @{ PolicyId = 'p1'; PolicyGuid = 'p2' })
                ($valid + @{ PolicyGuid = '00000000-0000-0000-0000-000000000000' })
                @{ value = @($valid); ResultData = @($valid) }
                @{ value = @($valid, @{ Policy = 'Owner' }) }
                @{ ResultData = '[{"Name":"Pilot","RuleId":"r1"}]' }
                @{ ResultData = '[{"Name":"Pilot","RuleId":"r1","ruleId":"fixture-private"}]' }
            )) {
            { & $command @Arguments -InputObject $invalid -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It 'makes zero <Verb> writes when the case hold getter response is malformed or ambiguous' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        $valid = '{"Name":"Pilot","RuleId":"r1","Policy":"Owner"}'
        foreach ($invalid in @(
                ('{"value":[' + $valid + ',{"Policy":"Owner"}]}')
                ('{"value":[' + $valid + ',{"Name":"Other","Policy":"Owner","PolicyName":"other"}]}')
                ('{"value":[' + $valid + ',{"Name":"Other","RuleId":"r1","Policy":"other"}]}')
                ('{"value":[' + $valid + ',{"value":[],"ResultData":[]}]}')
                ('{"value":[' + $valid + ',{"ErrorData":{"ErrorMessage":"fixture-private"}}]}')
                (ConvertTo-Json -Compress -InputObject @{ ResultData = "[$valid,{`"RuleId`":`"r2`",`"ruleId`":`"fixture-private`"}]" })
            )) {
            $fixture.DefaultRead = $invalid
            { Get-PurviewCaseHoldRule -Policy Owner | & $command @Arguments -Confirm:$false } | Should -Throw
        }
        @($fixture.Requests.Where({ $_.Command -ne 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It '<Verb> rejects shared assigned identifiers before filtering or dispatch' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($field in 'RuleId', 'ExchangeObjectId', 'ImmutableIdentity', 'ImmutableId', 'Id', 'Guid', 'Identity') {
            $shared = if ($field -in 'Guid', 'Identity') { '11111111-1111-1111-1111-111111111111' } else { 'shared-id' }
            $first = @{ RuleId = 'r1'; Name = 'Alpha'; Policy = 'Owner' }
            $first[$field] = $shared
            $second = @{ RuleId = 'r2'; Name = 'Beta'; Policy = 'Other' }
            $second[$field] = $shared.ToUpperInvariant()
            if ($field -notin 'Guid', 'Identity') {
                $second.Guid = '22222222-2222-2222-2222-222222222222'
            }
            $collection = @($first, $second)
            $fixture.DefaultRead = ConvertTo-Json -InputObject $collection -Compress
            { Get-PurviewCaseHoldRule -Policy Owner | & $command @Arguments -Confirm:$false } | Should -Throw '*same rule identity*'
            { & $command @Arguments -InputObject @{ value = $collection } -Confirm:$false } | Should -Throw '*same rule identity*'
            { & $command @Arguments -InputObject $collection -Confirm:$false } | Should -Throw '*same rule identity*'
        }
        @($fixture.Requests.Where({ $_.Command -ne 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It '<Verb> rejects malformed assigned identifiers before any pipeline write' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($field in 'RuleId', 'Guid', 'ExchangeObjectId', 'ImmutableIdentity', 'ImmutableId', 'Id') {
            foreach ($bad in @(@('r2', 'r3'), @{ id = 'r2' }, $false)) {
                $malformed = @{ Name = 'Beta'; Policy = 'Owner'; $field = $bad }
                $collection = @(@{ Name = 'Alpha'; RuleId = 'r1'; Policy = 'Owner' }, $malformed)
                $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = $collection } -Depth 6 -Compress
                { Get-PurviewCaseHoldRule | & $command @Arguments -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
                { & $command @Arguments -InputObject $malformed -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
                { & $command @Arguments -InputObject @{ ResultData = $collection } -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
            }
        }
        @($fixture.Requests.Where({ $_.Command -ne 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It '<Verb> prefers opaque ExchangeObjectId and Guid over a friendly Identity' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($field in 'ExchangeObjectId', 'Guid') {
            $record = @{ Name = 'Alpha'; Identity = 'Friendly'; $field = 'opaque-7' }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @($record) -Compress
            & $command @Arguments -InputObject $record -Confirm:$false
            Get-PurviewCaseHoldRule | & $command @Arguments -Confirm:$false
        }
        $writeRequests = @($fixture.Requests.Where({ $_.Command -eq "$Verb-CaseHoldRule" }))
        $writeRequests.Count | Should -Be 4
        $writeRequests.Parameters.Identity | Should -Be @('opaque-7', 'opaque-7', 'opaque-7', 'opaque-7')
    }

    It '<Verb> accepts several distinct native records with repeated aliases inside one record' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        $collection = @(
            @{ Name = 'Alpha'; RuleId = 'r1'; ExchangeObjectId = 'R1'; Policy = 'Owner' }
            @{ Name = 'Beta'; RuleId = 'r2'; Policy = 'Owner' }
        )
        & $command @Arguments -InputObject $collection -Confirm:$false
        $fixture.Requests.Parameters.Identity | Should -Be @('r1', 'r2')
    }

    It '<Verb> rejects outer ownership and error metadata before dispatch' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($field in 'value', 'ResultData') {
            $envelope = @{ $field = @(@{ Policy = 'Owner'; RuleId = 'r1' }) }
            foreach ($policyField in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName') {
                $invalid = $envelope + @{ $policyField = 'Other' }
                { & $command @Arguments -InputObject $invalid -Confirm:$false } | Should -Throw '*Ambiguous*'
                $fixture.DefaultRead = ConvertTo-Json -InputObject $invalid -Depth 6 -Compress
                { Get-PurviewCaseHoldRule | & $command @Arguments -Confirm:$false } | Should -Throw '*Ambiguous*'
            }
            foreach ($errorData in @(
                    @{ message = 'fixture-private' }
                    @{ innererror = @{ message = 'fixture-private' } }
                    @{ details = @(@{ message = 'fixture-private' }) }
                )) {
                $invalid = $envelope + @{ error = $errorData }
                $failure = { & $command @Arguments -InputObject $invalid -Confirm:$false } | Should -Throw -PassThru
                $failure.Exception.Message | Should -Match 'contains an error response'
                $failure.Exception.Message | Should -Not -Match 'fixture-private'
            }
        }
        @($fixture.Requests.Where({ $_.Command -ne 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It '<Verb> rejects malformed assigned identifiers in write acknowledgements' -ForEach $writes {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($field in 'RuleId', 'Guid', 'ExchangeObjectId', 'ImmutableIdentity', 'ImmutableId', 'Id') {
            foreach ($bad in @(@('r2', 'r3'), @{ id = 'r2' }, $false)) {
                $fixture.WriteReply = ConvertTo-Json -InputObject @{ Name = 'Pilot'; Policy = 'Owner'; $field = $bad } -Depth 5 -Compress
                { & $command @Arguments -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
                if ($Verb -ne 'Remove') {
                    { & $command @Arguments -Confirm:$false -PassThru } | Should -Throw '*invalid assigned identifier*'
                }
            }
        }
        @($fixture.Requests.Where({ $_.Command -eq 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It '<Verb> rejects contradictory opaque and GUID acknowledgements for a direct identity' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        foreach ($target in @(
                @{ Identity = 'r1'; Reply = '{"RuleId":"r2"}' }
                @{ Identity = 'r1'; Reply = '{"RuleId":"r2","Identity":"r1"}' }
                @{ Identity = '11111111-1111-1111-1111-111111111111'; Reply = '{"Identity":"22222222-2222-2222-2222-222222222222"}' }
                @{ Identity = '11111111-1111-1111-1111-111111111111'; Reply = '{"Guid":"22222222-2222-2222-2222-222222222222"}' }
            )) {
            $fixture.WriteReply = $target.Reply
            $fixture.DefaultRead = "[$($target.Reply)]"
            { & $command @Arguments -Identity $target.Identity -Confirm:$false } | Should -Throw '*write acknowledgement*'
            if ($Verb -eq 'Set') {
                { & $command @Arguments -Identity $target.Identity -PassThru } | Should -Throw '*could not confirm a unique record*'
            }
        }
        @($fixture.Requests.Where({ $_.Command -eq 'Get-CaseHoldRule' })).Count | Should -Be 0
    }

    It 'keeps the assigned target mandatory across Set acknowledgements and readback' {
        $fixture.WriteReply = '{"Name":"Alpha","RuleId":"r1","ExchangeObjectId":"opaque-7"}'
        $fixture.ReadReplies.Enqueue('[{"Name":"Alpha","RuleId":"r2","ExchangeObjectId":"opaque-7"}]')
        $fixture.ReadReplies.Enqueue('[{"Name":"r1","ExchangeObjectId":"opaque-7"}]')
        $fixture.ReadReplies.Enqueue('[{"Name":"Alpha","RuleId":"r1","ExchangeObjectId":"opaque-7"}]')
        (Set-PurviewCaseHoldRule -Identity r1 -Disabled $true -PassThru).RuleId | Should -BeExactly 'r1'
        $fixture.Requests.Count | Should -Be 4
    }

    It 'supports Set by canonical name through Identity when assigned identifiers are returned' {
        $fixture.WriteReply = '{"Name":"Alpha","RuleId":"r1"}'
        $fixture.DefaultRead = '[{"Name":"Alpha","RuleId":"r1"}]'
        (Set-PurviewCaseHoldRule -Identity Alpha -Disabled $true -PassThru).RuleId | Should -BeExactly 'r1'
        $fixture.Requests.Count | Should -Be 2
    }

    It 'rejects a malformed New or Set readback record before returning a name match' {
        $fixture.DefaultRead = '[{"Name":"Pilot","Policy":"Owner","RuleId":["r2","r3"]}]'
        { New-PurviewCaseHoldRule -Name Pilot -Policy Owner -PassThru } | Should -Throw '*could not confirm a unique record*'
        { Set-PurviewCaseHoldRule -Name Pilot -Disabled $true -PassThru } | Should -Throw '*could not confirm a unique record*'
        $fixture.Requests.Count | Should -Be 4
    }

    It '<Verb> detects active tenant drift after dispatch with a tenant override' -ForEach $writes {
        $command = "$Verb-PurviewCaseHoldRule"
        $fixture.DriftCommand = "$Verb-CaseHoldRule"
        $failure = { & $command @Arguments -TenantId 'selected-tenant' -Confirm:$false } | Should -Throw -PassThru
        $failure.Exception.Message | Should -Match 'connection changed|active tenant'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Verb> rejects nested write errors without leaking the payload' -ForEach $writes {
        $command = "$Verb-PurviewCaseHoldRule"
        $fixture.WriteReply = ConvertTo-Json -Compress -InputObject @{
            ResultData = '[{"Name":"Pilot"},{"error":{"details":[{"message":"fixture-private"}]}}]'
        }
        $failure = { & $command @Arguments -Confirm:$false } | Should -Throw -PassThru
        $failure.Exception.Message | Should -Match 'reported that'
        $failure.Exception.Message | Should -Not -Match 'fixture-private'
        $fixture.Requests.Count | Should -Be 1
    }

    It 'creates with bounded readback filtered by parent ownership' {
        $fixture.WriteReply = '{"Name":"Pilot","RuleId":"r1","PolicyName":"Owner","PolicyId":"p1"}'
        $fixture.ReadReplies.Enqueue('[]')
        $fixture.ReadReplies.Enqueue('[]')
        $fixture.ReadReplies.Enqueue('{"value":[{"Name":"Pilot","RuleId":"other","PolicyName":"Other"},{"Name":"Pilot","RuleId":"r1","Policy":"Owner","PolicyGuid":"p1"}]}')
        (New-PurviewCaseHoldRule -Name Pilot -Policy Owner -PassThru).RuleId | Should -BeExactly 'r1'
        $fixture.Requests.Command | Should -Be @('New-CaseHoldRule', 'Get-CaseHoldRule', 'Get-CaseHoldRule', 'Get-CaseHoldRule')
    }

    It 'rejects contradictory create ownership or an ambiguous write acknowledgement before readback' {
        foreach ($ack in @(
                '{"Name":"Pilot","PolicyName":"fixture-private"}'
                '{"Name":"Pilot","PolicyId":"p1","PolicyGuid":"p2"}'
                '{"value":[],"ResultData":[]}'
                '{"ResultData":"[{\"Name\":\"Pilot\",\"RuleId\":\"r1\",\"RuleId\":\"fixture-private\"}]"}'
            )) {
            $fixture.WriteReply = $ack
            foreach ($passThru in $false, $true) {
                $failure = { New-PurviewCaseHoldRule -Name Pilot -Policy Owner -PassThru:$passThru } | Should -Throw -PassThru
                $failure.Exception.Message | Should -Not -Match 'fixture-private'
            }
        }
        @($fixture.Requests.Where({ $_.Command -ne 'New-CaseHoldRule' })).Count | Should -Be 0
    }

    It 'checks Set readback against both the pipeline rule and its parent' {
        $inputRecord = @{ Name = 'Pilot'; RuleId = 'r1'; PolicyId = 'p1' }
        $fixture.WriteReply = '{"Name":"Pilot","RuleId":"r1","PolicyGuid":"p1"}'
        $fixture.ReadReplies.Enqueue('{"value":[{"Name":"Pilot","RuleId":"r1","PolicyId":"other"}]}')
        $fixture.ReadReplies.Enqueue('{"value":[{"Name":"Pilot","RuleId":"other","PolicyId":"p1"}]}')
        $fixture.ReadReplies.Enqueue('{"value":[{"Name":"Pilot","RuleId":"r1","PolicyGuid":"p1"}]}')
        $result = $inputRecord | Set-PurviewCaseHoldRule -Disabled $true -PassThru
        $result.RuleId | Should -BeExactly 'r1'
        $fixture.Requests.Count | Should -Be 4
    }

    It 'rejects Set and Remove acknowledgements that contradict pipeline policy ownership' -ForEach $pipelineWrites {
        $command = "$Verb-PurviewCaseHoldRule"
        $fixture.WriteReply = '{"Name":"Pilot","RuleId":"r1","PolicyGuid":"other"}'
        { @{ Name = 'Pilot'; RuleId = 'r1'; PolicyId = 'p1' } | & $command @Arguments -Confirm:$false } |
            Should -Throw '*write acknowledgement*'
        $fixture.Requests.Count | Should -Be 1
    }

    It 'stops after three unverified readbacks and detects drift during a later readback' {
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","RuleId":"r1","Policy":"Other"}]}'
        { New-PurviewCaseHoldRule -Name Pilot -Policy Owner -PassThru } | Should -Throw '*could not confirm a unique record*'
        $fixture.Requests.Count | Should -Be 4
        $fixture.Requests.Clear()
        $fixture.DriftCommand = 'Get-CaseHoldRule'
        { Set-PurviewCaseHoldRule -Identity r1 -Disabled $true -TenantId 'selected-tenant' -PassThru } |
            Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 2
    }
}
