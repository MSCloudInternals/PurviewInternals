[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery variables as test data.')]
param()

Describe 'Wave 15A device policies and management role assignments' {
    BeforeDiscovery {
        $writes = @(
            @{ Verb = 'New'; Resource = 'DeviceTenantPolicy'; Arguments = @{ Name = 'Pilot'; Comment = 'Created' } }
            @{ Verb = 'Set'; Resource = 'DeviceTenantPolicy'; Arguments = @{ Name = 'Pilot'; Comment = '' } }
            @{ Verb = 'Remove'; Resource = 'DeviceTenantPolicy'; Arguments = @{ Name = 'Pilot' } }
            @{ Verb = 'New'; Resource = 'DeviceConfigurationPolicy'; Arguments = @{ Name = 'Pilot'; Enabled = $false } }
            @{ Verb = 'Set'; Resource = 'DeviceConfigurationPolicy'; Arguments = @{ Name = 'Pilot'; Enabled = $false } }
            @{ Verb = 'Remove'; Resource = 'DeviceConfigurationPolicy'; Arguments = @{ Name = 'Pilot' } }
            @{ Verb = 'New'; Resource = 'ManagementRoleAssignment'; Arguments = @{ Name = 'Pilot'; Role = 'Reader'; User = 'user@example.com' } }
            @{ Verb = 'Remove'; Resource = 'ManagementRoleAssignment'; Arguments = @{ Name = 'Pilot' } }
        )
        $pipelineWrites = @($writes.Where({ $_.Verb -ne 'New' }))
        $returningWrites = @($writes.Where({ $_.Verb -ne 'Remove' }))
    }

    BeforeEach {
        $fixture = @{
            WriteReply = '{"value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]}'
            ReadReplies = [System.Collections.Generic.Queue[string]]::new()
            DefaultRead = '[]'
            DriftCommand = ''
            Connection = [pscustomobject]@{ TenantId = 'active-tenant' }
            Requests = [System.Collections.Generic.List[object]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:wave15aConnection = @{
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
            $script:purviewPortalSession = $script:wave15aConnection.Session
            $script:purviewPortalConnection = $script:wave15aConnection.Connection
            $script:purviewPortalHeaders = $script:wave15aConnection.Headers
            Remove-Variable wave15aConnection -Scope Script
        }
    }

    It '<Verb>-<Resource> honors WhatIf and routes the mutation with its typed parameters' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        & $command @Arguments -WhatIf
        $fixture.Requests.Count | Should -Be 0

        @(& $command @Arguments -TenantId 'selected-tenant' -Confirm:$false).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly "$Verb-$Resource"
        $request.Method | Should -BeExactly 'Post'
        $request.Uri.AbsolutePath | Should -BeExactly '/apiproxy/admin/Beta/selected-tenant/InvokeCommand'
        if ($Resource -eq 'ManagementRoleAssignment') {
            $request.Page | Should -BeExactly 'Permissions'
            $request.Referer | Should -Match '/permissions$'
            $request.ServiceType | Should -BeNullOrEmpty
            $request.SessionServiceType | Should -BeNullOrEmpty
        }
        else {
            $request.Page | Should -BeExactly 'InformationProtection'
            $request.Referer | Should -Match '/informationprotection$'
            $request.ServiceType | Should -BeExactly 'Ucc'
        }
        foreach ($key in $Arguments.Keys) {
            $wireKey = if ($key -eq 'Name' -and $Verb -ne 'New') { 'Identity' } else { $key }
            $request.Parameters[$wireKey] | Should -BeExactly $Arguments[$key]
        }
        if ($Verb -eq 'Remove') {
            $request.Parameters.Confirm | Should -BeFalse
        }
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Headers['x-servicetype'] | Should -BeExactly 'inherited-session'
        }
    }

    It 'rejects empty mutations and missing or invalid assignees before any request' {
        { Set-PurviewDeviceTenantPolicy -Name Pilot } | Should -Throw '*at least one update*'
        { Set-PurviewDeviceConfigurationPolicy -Identity Pilot -AdditionalParameters @{} } | Should -Throw '*at least one update*'
        { New-PurviewManagementRoleAssignment -Role Reader } | Should -Throw '*valid assignee*'
        { New-PurviewManagementRoleAssignment -Role Reader -User ' ' } | Should -Throw '*valid assignee*'
        { New-PurviewManagementRoleAssignment -Role Reader -AdditionalParameters @{ SecurityGroup = @('group') } } | Should -Throw '*valid assignee*'
        { New-PurviewManagementRoleAssignment -Role Reader -User user -AdditionalParameters @{ User = 'other' } } | Should -Throw '*reserved*'
        $fixture.Requests.Count | Should -Be 0
    }

    It 'accepts an assignee in AdditionalParameters and reads back a server-named assignment by assigned ID' {
        $fixture.DefaultRead = '[{"Name":"Unrelated","ExchangeObjectId":"other"},{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]'
        $result = New-PurviewManagementRoleAssignment -Role Reader -AdditionalParameters @{ SecurityGroup = 'group' } -PassThru
        $result.ExchangeObjectId | Should -BeExactly 'assigned-1'
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[0].Parameters.SecurityGroup | Should -BeExactly 'group'
        $fixture.Requests[0].Parameters.ContainsKey('Name') | Should -BeFalse
        $fixture.Requests[1].Command | Should -BeExactly 'Get-ManagementRoleAssignment'
        $fixture.Requests[1].ServiceType | Should -BeNullOrEmpty
        $fixture.Requests[1].SessionServiceType | Should -BeNullOrEmpty
    }

    It 'rejects role and assignee contradictions on an unnamed assignment before readback' {
        foreach ($reply in @(
                '{"Name":"Pilot","ExchangeObjectId":"assigned-1","Role":"Other"}'
                '{"Name":"Pilot","ExchangeObjectId":"assigned-1","User":"other@example.com"}'
                '{"Name":"Pilot","Role":"Reader","User":"user@example.com"}'
            )) {
            $fixture.WriteReply = $reply
            foreach ($passThru in $false, $true) {
                { New-PurviewManagementRoleAssignment -Role Reader -User user@example.com -PassThru:$passThru } | Should -Throw '*write acknowledgement*'
            }
        }
        $fixture.Requests.Count | Should -Be 6
    }

    It 'rejects a native assignment envelope carrying outer role ownership' {
        $record = @{ Name = 'Pilot'; ExchangeObjectId = 'assigned-1' }
        $response = @{ Role = 'Reader'; value = @($record) }
        { Remove-PurviewManagementRoleAssignment -InputObject $response -Confirm:$false } | Should -Throw '*Ambiguous*'
        $fixture.Requests.Count | Should -Be 0
    }

    It '<Verb>-<Resource> detects active-tenant drift with explicit TenantId' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        $fixture.DriftCommand = "$Verb-$Resource"
        { & $command @Arguments -TenantId 'selected-tenant' -Confirm:$false } | Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Verb>-<Resource> chooses opaque assigned IDs over a display Identity in getter records and native envelopes' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $arguments = $Arguments.Clone()
        $arguments.Remove('Name')
        foreach ($field in 'ExchangeObjectId', 'Guid') {
            $record = @{ Name = 'Pilot'; Identity = 'display'; $field = 'assigned-1' }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @{ ResultData = @($record) } -Compress -Depth 5
            $fixture.WriteReply = $fixture.DefaultRead
            & $getter -Identity 'assigned-1' | & $command @arguments -Confirm:$false
            $fixture.Requests[-1].Command | Should -BeExactly "$Verb-$Resource"
            $fixture.Requests[-1].Parameters.Identity | Should -BeExactly 'assigned-1'
            & $command @arguments -InputObject @{ value = @($record) } -Confirm:$false
            $fixture.Requests[-1].Parameters.Identity | Should -BeExactly 'assigned-1'
        }
        $fixture.Requests.Count | Should -Be 6
    }

    It '<Verb>-<Resource> sends zero writes on malformed, ambiguous, or erroneous collections' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $arguments = $Arguments.Clone()
        $arguments.Remove('Name')
        $valid = @{ Name = 'Pilot'; ExchangeObjectId = 'assigned-1' }
        foreach ($invalid in @(
                @{ Name = 'Outer'; value = @($valid) }
                @{ value = @($valid); ResultData = @($valid) }
                @{ value = @($valid, @{ Name = 'Other'; Guid = @('fixture-private') }) }
                @{ ResultData = @($valid, @{ Name = 'Other'; Identity = @{ Id = 'fixture-private' } }) }
                @{ value = @($valid, @{ Name = 'Other'; ExchangeObjectId = 'ASSIGNED-1'; Guid = 'other-1' }) }
                @{ value = @($valid, @{ Name = 'Other'; Guid = 'ASSIGNED-1' }) }
                @{ ResultData = @($valid, @{ error = @{ innererror = @{ message = 'fixture-private' } } }) }
            )) {
            $fixture.DefaultRead = ConvertTo-Json -InputObject $invalid -Compress -Depth 8
            $failure = { & $getter -Name Pilot | & $command @arguments -Confirm:$false } | Should -Throw -PassThru
            $failure.Exception.Message | Should -Not -Match 'fixture-private'
            $failure = { & $command @arguments -InputObject $invalid -Confirm:$false } | Should -Throw -PassThru
            $failure.Exception.Message | Should -Not -Match 'fixture-private'
        }
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It '<Verb>-<Resource> sends zero writes when multiple records match the requested name' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $arguments = $Arguments.Clone()
        $arguments.Remove('Name')
        $fixture.DefaultRead = '[{"Name":"Pilot","Guid":"first-id"},{"Name":"PILOT","Guid":"second-id"}]'
        { & $getter -Name Pilot | & $command @arguments -Confirm:$false } | Should -Throw '*Multiple records match*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Verb>-<Resource> rejects a contradictory, missing, malformed, or erroneous write acknowledgement' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        $passThruOptions = if ($Verb -eq 'Remove') { $false } else { $false, $true }
        foreach ($reply in @(
                '{"value":[{"Name":"Other","ExchangeObjectId":"assigned-1"}]}'
                '{"value":[]}'
                '{"Name":"Pilot","ExchangeObjectId":["assigned-1"]}'
                '{"Name":"Pilot","value":[{"Name":"Pilot","Guid":"assigned-1"}]}'
                '{"ResultData":[{"Name":"Pilot","ErrorData":{"Details":[{"Message":"fixture-private"}]}}]}'
            )) {
            $fixture.WriteReply = $reply
            foreach ($passThru in $passThruOptions) {
                $options = if ($passThru) { @{ PassThru = $true } } else { @{} }
                $failure = { & $command @Arguments @options -Confirm:$false } | Should -Throw -PassThru
                $failure.Exception.Message | Should -Not -Match 'fixture-private'
            }
        }
        @($fixture.Requests.Where({ $_.Command -like 'Get-*' })).Count | Should -Be 0
    }

    It '<Verb>-<Resource> reads at most three times and requires the acknowledged assigned identifier' -ForEach $returningWrites {
        $command = "$Verb-Purview$Resource"
        $fixture.DefaultRead = '[{"Name":"Pilot","ExchangeObjectId":"wrong-id"}]'
        { & $command @Arguments -PassThru } | Should -Throw '*could not confirm a unique record*'
        $fixture.Requests.Count | Should -Be 4
        @($fixture.Requests.Where({ $_.Command -eq "Get-$Resource" })).Count | Should -Be 3

        $fixture.Requests.Clear()
        $fixture.ReadReplies.Enqueue('[]')
        $fixture.ReadReplies.Enqueue($fixture.DefaultRead)
        $fixture.ReadReplies.Enqueue('[{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]')
        $result = & $command @Arguments -PassThru
        $result.ExchangeObjectId | Should -BeExactly 'assigned-1'
        $fixture.Requests.Count | Should -Be 4
    }

    It '<Verb>-<Resource> rejects drift and malformed collections during readback' -ForEach $returningWrites {
        $command = "$Verb-Purview$Resource"
        $fixture.DefaultRead = '[{"Name":"Pilot","ExchangeObjectId":"assigned-1"},{"Name":"Other","Guid":"ASSIGNED-1"}]'
        { & $command @Arguments -PassThru } | Should -Throw '*could not confirm a unique record*'
        $fixture.Requests.Count | Should -Be 2

        $fixture.Requests.Clear()
        $fixture.DriftCommand = "Get-$Resource"
        { & $command @Arguments -PassThru -TenantId 'selected-tenant' } | Should -Throw '*connection changed*'
        $fixture.Requests.Count | Should -Be 2
    }

    It '<Verb>-<Resource> rejects a write reply for a different assigned ID with the same name' -ForEach $pipelineWrites {
        $command = "$Verb-Purview$Resource"
        $arguments = $Arguments.Clone()
        $arguments.Remove('Name')
        $inputRecord = @{ Name = 'Pilot'; Identity = 'display'; ExchangeObjectId = 'different-id' }
        $options = if ($Verb -eq 'Set') { @(@{}, @{ PassThru = $true }) } else { @(@{}) }
        foreach ($option in $options) {
            { & $command @arguments @option -InputObject $inputRecord -Confirm:$false } | Should -Throw '*write acknowledgement*'
        }
        @($fixture.Requests.Where({ $_.Command -like 'Get-*' })).Count | Should -Be 0
    }
}
