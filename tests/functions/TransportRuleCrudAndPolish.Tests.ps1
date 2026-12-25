[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes the discovery variables as test data.')]
param()

Describe 'Exchange transport rule lifecycle' {
    BeforeDiscovery {
        $operations = @(
            foreach ($verb in 'New', 'Set', 'Enable', 'Disable', 'Remove') {
                @{ Command = "$verb-PurviewTransportRule"; Backend = "$verb-TransportRule"; Verb = $verb }
            }
        )
        $targeted = $operations.Where({ $_.Verb -ne 'New' })
        $readbacks = $operations.Where({ $_.Verb -ne 'Remove' })
        $extraParameters = $operations.Where({ $_.Verb -in 'New', 'Set' })
    }

    BeforeEach {
        $updateArgs = if ($Verb -eq 'Set') { @{ Priority = 0; Comments = ''; Mode = 'Audit' } } else { @{} }
        $writeArgs = if ($Verb -eq 'New') {
            @{ Name = 'Pilot'; Priority = 1; Mode = 'AuditAndNotify'; Comments = 'Test'; Enabled = $false }
        }
        else { $updateArgs + @{ Identity = 'Pilot' } }
        $fixture = @{
            WriteReply = '{"value":[]}'
            DefaultRead = '[]'
            DriftCommand = ''
            Connection = [pscustomobject]@{ TenantId = 'active-tenant' }
            Requests = [System.Collections.Generic.List[object]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:wave18Connection = @{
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
            else { $fixture.DefaultRead }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave18Connection.Session
            $script:purviewPortalConnection = $script:wave18Connection.Connection
            $script:purviewPortalHeaders = $script:wave18Connection.Headers
            Remove-Variable wave18Connection -Scope Script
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
        $fixture.Requests[0].SessionServiceType | Should -BeNullOrEmpty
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
                $Headers['x-clientpage'] -eq 'MailFlowRules' -and
                $Headers.Referer -eq 'https://purview.microsoft.com/mailflow/rules'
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
        foreach ($key in 'Confirm', 'TenantId', 'Identity', 'Name', 'AdditionalHeaders', 'ExcludeDefaultHeaders', 'Priority', 'Mode', 'Comments') {
            { & $Command @writeArgs -AdditionalParameters @{ Keys = 'shadow'; $key = 'blocked' } -Confirm:$false } |
                Should -Throw '*reserved parameter*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects invalid names before creation' {
        foreach ($invalid in '   ', "bad`nname") {
            { New-PurviewTransportRule -Name $invalid } | Should -Throw '*valid Exchange transport rule name*'
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It 'rejects an empty Set before dispatch' {
        { Set-PurviewTransportRule -Name Pilot -AdditionalParameters @{} -WhatIf } | Should -Throw '*at least one update*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops on active tenant drift' -ForEach $operations {
        $fixture.DriftCommand = $Backend
        { & $Command @writeArgs -TenantId override -Confirm:$false } | Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Command> uses the assigned RuleId from the getter' -ForEach $targeted {
        $fixture.DefaultRead = '[{"RuleId":"rule-1","Name":"Pilot"}]'
        Get-PurviewTransportRule | & $Command @updateArgs -Confirm:$false
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly 'rule-1'
    }

    It '<Command> validates every getter record before any write' -ForEach $targeted {
        foreach ($bad in @(
            '[{"Name":"Pilot"},{"RuleId":["bad"]}]'
            '[{"Name":"Pilot"},{"Name":"pilot"}]'
            '[{"Name":"Pilot"},{"Name":"bad\nname"}]'
            '{"Name":"Pilot","value":[{"Name":"Other"}]}'
            '{"ResultData":"[{\"Name\":\"One\",\"Name\":\"Two\"}]"}'
            '{"ResultData":"["}'
        )) {
            $fixture.DefaultRead = $bad
            { Get-PurviewTransportRule | & $Command @updateArgs -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Where({ $_.Command -ne 'Get-TransportRule' }).Count | Should -Be 0
    }

    It '<Command> rejects invalid display identities even on filtered-out assigned rules' -ForEach $targeted {
        foreach ($field in 'Name', 'DisplayName', 'Identity', 'UnrestrictedName', 'RuleCollectionName') {
            $bad = @{ RuleId = 'r2'; Name = 'B' }
            $bad[$field] = "B`nC`0"
            $fixture.DefaultRead = ConvertTo-Json @{ value = @(@{ RuleId = 'r1'; Name = 'A' }, $bad) } -Depth 5
            { Get-PurviewTransportRule -Name A | & $Command @updateArgs -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Count | Should -Be 5
        $fixture.Requests.Where({ $_.Command -ne 'Get-TransportRule' }).Count | Should -Be 0
    }

    It '<Command> rejects a singleton object in value before dispatch' -ForEach $targeted {
        $fixture.DefaultRead = '{"value":{"RuleId":"a","Name":"A"}}'
        { Get-PurviewTransportRule | & $Command @updateArgs -Confirm:$false } | Should -Throw
        $fixture.Requests.Count | Should -Be 1
        $fixture.Requests.Where({ $_.Command -ne 'Get-TransportRule' }).Count | Should -Be 0
    }

    It '<Command> rejects an acknowledgement contradicting the explicit GUID without PassThru' -ForEach $targeted {
        $fixture.WriteReply = '{"value":[{"RuleId":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}]}'
        { & $Command @updateArgs -Identity 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' -Confirm:$false } |
            Should -Throw '*acknowledgement*'
        $fixture.Requests.Count | Should -Be 1
        $fixture.Requests[0].Command | Should -Be $Backend
    }

    It '<Command> stops before the second write on contradictory assigned evidence' -ForEach $targeted {
        $fixture.DefaultRead = '{"value":[{"RuleId":"r1","Name":"A"},{"RuleId":"r2","Name":"B"}]}'
        $fixture.WriteReply = '{"value":[{"RuleId":"other","Name":"A"}]}'
        { Get-PurviewTransportRule | & $Command @updateArgs -Confirm:$false } | Should -Throw '*acknowledgement*'
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[1].Parameters.Identity | Should -Be 'r1'
        $fixture.Requests.Where({ $_.Command -eq $Backend -and $_.Parameters.Identity -eq 'r2' }).Count | Should -Be 0
    }

    It '<Command> reads back on the same Exchange route' -ForEach $readbacks {
        $state = if ($Verb -eq 'Disable') { 'Disabled' } else { 'Enabled' }
        $fixture.DefaultRead = ConvertTo-Json @{ value = @(@{ Name = 'Pilot'; State = $state }) }
        (& $Command @writeArgs -PassThru -TenantId override -Confirm:$false).Name | Should -Be Pilot
        $fixture.Requests.Count | Should -Be 2
        $request = $fixture.Requests[1]
        $request.Command | Should -Be 'Get-TransportRule'
        $request.Uri.AbsolutePath | Should -Match '/override/InvokeCommand$'
        $request.Page | Should -BeExactly 'MailFlowRules'
        $request.Referer | Should -Match '/mailflow/rules$'
        $request.ServiceType | Should -BeNullOrEmpty
        $request.SessionServiceType | Should -BeNullOrEmpty
    }

    It '<Command> stops after three unsuccessful reads' -ForEach $readbacks {
        $fixture.DefaultRead = '[{"Name":"Pilot","State":"Pending"}]'
        if ($Verb -in 'New','Set') { $fixture.DefaultRead = '[]' }
        { & $Command @writeArgs -PassThru -Confirm:$false } | Should -Throw '*could not confirm*'
        $fixture.Requests.Count | Should -Be 4
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It '<Command> requires canonical name evidence' -ForEach $targeted.Where({ $_.Verb -ne 'Remove' }) {
        $fixture.DefaultRead = ConvertTo-Json @{ value = @(@{ Name = 'Other'; Identity = 'Pilot'; State = "${Verb}d" }) }
        { & $Command @updateArgs -Name Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm*'
    }
}

Describe 'Entra paging and safe projections' {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
    }

    It 'forwards the continuation and filters the combined role list' {
        Mock Invoke-PurviewRegisteredRoute {
            if ($Body.pagingContext.Token -eq 'next') {
                return @{ data = @{ CurrentPage = @(@{ Name = 'Pilot'; TemplateId = 'id'; Users = @(@{ Id = 'a' }) }); MorePagesAvailable = $false } }
            }
            @{ data = @{ CurrentPage = @(@{ Name = 'Other' }); MorePagesAvailable = $true; PagingContext = @{ Token = 'next' } } }
        } -ModuleName PurviewInternals
        (Get-PurviewEntraRole -AssignedOnly -TemplateId id -Name 'Pil*').DisplayName | Should -Be Pilot
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'redacts continuation request errors and withholds partial results' {
        Mock Invoke-PurviewRegisteredRoute {
            if ($Body.pagingContext) { throw "Failed with $($Body.pagingContext)" }
            @{ data = @{ CurrentPage = @(@{ Name = 'First' }); MorePagesAvailable = $true; PagingContext = 'private-token' } }
        } -ModuleName PurviewInternals
        $received = [System.Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewEntraRole | ForEach-Object { $received.Add($_) } } | Should -Throw '*paging failed on page 2*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'private-token'
        $received.Count | Should -Be 0
    }

    It 'detects reordered keys inside arrays without changing the continuation request' {
        Mock Invoke-PurviewRegisteredRoute {
            $token = if ($Body.pagingContext) {
                [pscustomobject][ordered]@{ offset = 42; ContinuationToken = 'CANARY' }
            }
            else {
                [ordered]@{ ContinuationToken = 'CANARY'; offset = 42 }
            }
            @{ data = @{ CurrentPage = @(); MorePagesAvailable = $true; PagingContext = @{ list = @($token, 1) } } }
        } -ModuleName PurviewInternals
        $failure = { Get-PurviewEntraRole } | Should -Throw '*paging failed on page 2*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'CANARY'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Body.pagingContext -and $Body.pagingContext.list[0].ContinuationToken -eq 'CANARY'
        }
    }

    It 'distinguishes ordered arrays and typed scalars in continuation keys' {
        $pages = [System.Collections.Generic.Queue[object]]::new()
        $pages.Enqueue(@(1, 2))
        $pages.Enqueue(@(2, 1))
        $pages.Enqueue(@('2', 1))
        Mock Invoke-PurviewRegisteredRoute {
            if ($pages.Count) {
                return @{ data = @{ CurrentPage = @(); MorePagesAvailable = $true; PagingContext = @{ list = $pages.Dequeue() } } }
            }
            @{ data = @{ CurrentPage = @(@{ Name = 'Last' }); MorePagesAvailable = $false } }
        } -ModuleName PurviewInternals
        (Get-PurviewEntraRole).DisplayName | Should -Be Last
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'withholds all roles when a later page contains <Shape>' -ForEach @(
        @{ Shape = 'missing CurrentPage'; Invalid = @{} }
        @{ Shape = 'scalar CurrentPage'; Invalid = @{ CurrentPage = 'CANARY' } }
        @{ Shape = 'singleton object'; Invalid = @{ CurrentPage = @{ Name = 'CANARY' } } }
        @{ Shape = 'null entry'; Invalid = @{ CurrentPage = @($null) } }
        @{ Shape = 'string entry'; Invalid = @{ CurrentPage = @(@{ Name = 'Good' }, 'CANARY') } }
        @{ Shape = 'array entry'; Invalid = @{ CurrentPage = @(, @('CANARY')) } }
    ) {
        Mock Invoke-PurviewRegisteredRoute {
            if ($Body.pagingContext) { return @{ data = $Invalid + @{ MorePagesAvailable = $false } } }
            @{ data = @{ CurrentPage = @(@{ Name = 'First' }); MorePagesAvailable = $true; PagingContext = 'CANARY' } }
        } -ModuleName PurviewInternals
        $received = [System.Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewEntraRole | ForEach-Object { $received.Add($_) } } | Should -Throw '*paging failed on page 2*' -PassThru
        $failure.Exception.Message | Should -Not -Match 'CANARY'
        $received.Count | Should -Be 0
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'bounds paging after <Limit> pages without disclosing tokens' -ForEach @( @{ Limit = 2 }, @{ Limit = 50 } ) {
        Mock Invoke-PurviewRegisteredRoute {
            $index = if ($Limit -eq 2) { 1 } else { 1 + $Body.pagingContext.Index }
            @{ data = @{ CurrentPage = @(); MorePagesAvailable = $true; PagingContext = @{ Index = $index; Token = 'private' } } }
        } -ModuleName PurviewInternals
        $failure = { Get-PurviewEntraRole } | Should -Throw "*paging failed on page $Limit.*" -PassThru
        $failure.Exception.Message | Should -Not -Match 'private'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times $Limit -Exactly
    }

    It 'safely reads evidence settings with flag <Flag>' -ForEach @(
        @{ Flag = 'false'; Days = '42'; Enabled = $false; Retention = 42 }
        @{ Flag = 'invalid'; Days = 'invalid'; Enabled = $null; Retention = $null }
    ) {
        Mock Get-PurviewPolicyConfigState {
            [pscustomobject]@{ EndpointDlpSettings = @([pscustomobject]@{
                Setting = 'EvidenceStoreSettings'
                Value = @{ FileEvidenceIsEnabled = $Flag; NumberOfDaysToRetain = $Days }
            }) }
        } -ModuleName PurviewInternals
        $result = Get-PurviewEndpointDlpEvidenceCollectionSetting
        $result.Enabled | Should -Be $Enabled
        $result.RetentionDays | Should -Be $Retention
    }

    It 'continues past invalid dates in <Command>' -ForEach @(
        @{ Command = 'Get-PurviewAdaptiveScope'; Field = 'CreatedDateTime' }
        @{ Command = 'Get-PurviewInformationBarrierPolicy'; Field = 'CreatedDateTime' }
        @{ Command = 'Get-PurviewDevice'; Field = 'LastSeen' }
    ) {
        $rows = foreach ($date in 'invalid','2026-01-01T03:00:00+03:00') {
            [pscustomobject]@{ Name = $date; ComputerDnsName = $date; WhenCreatedUTC = $date; CreatedDateTime = $date; LastSeen = $date }
        }
        Mock Invoke-PurviewRegisteredRoute { @{ ResultData = $rows } } -ModuleName PurviewInternals
        Mock Invoke-PurviewProxyRequest { [pscustomobject]@{ value = $rows } } -ModuleName PurviewInternals
        $result = @(& $Command)
        $result.Count | Should -Be 2
        $result[0].$Field | Should -BeNullOrEmpty
        $result[1].$Field.ToString('o') | Should -BeExactly '2026-01-01T00:00:00.0000000Z'
    }
}
