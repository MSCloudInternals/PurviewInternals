[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery data and shares setup variables with tests.')]
param()

Describe 'Wave 24A Admin API CRUD completions' {
    BeforeDiscovery {
        $org = @{ Path = '/settings'; Page = 'Settings'; Getter = 'Get-OrganizationConfig' }
        $assignment = @{ Path = '/permissions'; Page = 'Permissions'; Getter = 'Get-ManagementRoleAssignment' }
        $role = @{ Path = '/settings/purviewpermissions'; Page = 'purviewpermissions@permission'; Getter = 'Get-ManagementRole' }
        $admin = @{ Path = '/ediscovery'; Page = 'ediscovery@scc'; Getter = 'Get-eDiscoveryCaseAdmin'; Ucc = $true }
        $writes = @(
            $org + @{
                Backend = 'Set-OrganizationConfig'
                Arguments = @{ AuditDisabled = $false; MailTipsAllTipsEnabled = $false; MailTipsExternalRecipientsTipsEnabled = $true
                    MailTipsGroupMetricsEnabled = $false; MailTipsLargeAudienceThreshold = 42; OAuth2ClientProfileEnabled = $true; SendFromAliasEnabled = $true }
                Record = @{ AuditDisabled = $false; OrganizationId = 'org' }
                Conflict = @{ AuditDisabled = $true }
            }
            $assignment + @{
                Backend = 'Set-ManagementRoleAssignment'
                Arguments = @{ Identity = 'Old'; Name = 'Pilot'; Enabled = $false; CustomRecipientWriteScope = 'Team'
                    CustomConfigWriteScope = 'Config'; RecipientRelativeWriteScope = 'Self'; ExclusiveRecipientWriteScope = 'Users'; ExclusiveConfigWriteScope = 'Servers' }
                Record = @{ Name = 'Pilot'; Enabled = $false; Id = 'a1' }
                Conflict = @{ Name = 'Pilot'; Enabled = $true }
            }
            $role + @{
                Backend = 'New-ManagementRole'
                Arguments = @{ Name = 'Pilot'; Parent = 'Reader'; Description = 'Custom role' }
                Record = @{ Name = 'Pilot'; RoleId = 'r1'; Parent = 'Reader' }
                Conflict = @{ Name = 'Pilot'; Parent = 'Other' }
            }
            $role + @{
                Backend = 'Remove-ManagementRole'; Arguments = @{ Identity = 'Pilot'; Recurse = $true }
                Record = @{ Name = 'Pilot'; RoleId = 'r1' }
                Conflict = @{ Name = 'Other' }
            }
            foreach ($verb in 'Add', 'Remove') {
                $admin + @{
                    Backend = "$verb-eDiscoveryCaseAdmin"; Arguments = @{ User = 'pilot@example.test' }
                    Record = @{ User = 'pilot@example.test'; UserId = 'u1' }
                    Conflict = @{ User = 'other@example.test' }
                }
            }
        )
        $returning = $writes.Where({ $_.Backend -notlike 'Remove-*' })
        $reads = @($org, $assignment, $role, $admin, @{
            Getter = 'Get-TransportConfig'; Page = 'Journaling'; Path = '/datagovernance/journaling'
        })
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
            $script:wave24aConnection = @{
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
            $script:purviewPortalSession = $script:wave24aConnection.Session
            $script:purviewPortalConnection = $script:wave24aConnection.Connection
            $script:purviewPortalHeaders = $script:wave24aConnection.Headers
            Remove-Variable wave24aConnection -Scope Script
        }
    }

    It '<Backend> honors WhatIf and sends only command parameters on the requested route' -ForEach $writes {
        $command = $Backend -replace '^([^-]+)-', '$1-Purview'
        & $command @Arguments -WhatIf
        $fixture.Requests.Count | Should -Be 0
        $fixture.WriteReply = ConvertTo-Json -InputObject @{ value = @($Record) } -Depth 5
        @(& $command @Arguments -Confirm:$false -TenantId selected -AdditionalParameters @{ Extra = 'value' }).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly $Backend
        $request.Method | Should -Be 'Post'
        $request.Uri.AbsolutePath | Should -Be '/apiproxy/admin/Beta/selected/InvokeCommand'
        $request.Page | Should -BeExactly $Page
        $request.Referer | Should -BeExactly "https://purview.microsoft.com$Path"
        if ($Ucc) { $request.ServiceType | Should -BeExactly 'Ucc' }
        else {
            $request.ServiceType | Should -BeNullOrEmpty
            $request.SessionServiceType | Should -BeNullOrEmpty
        }
        $expected = $Arguments + @{ Extra = 'value' }
        if ($Backend -like 'Remove-*') { $expected.Confirm = $false }
        $request.Parameters.psbase.Count | Should -Be $expected.Count
        foreach ($key in $expected.Keys) {
            ConvertTo-Json -InputObject $request.Parameters[$key] | Should -BeExactly (ConvertTo-Json -InputObject $expected[$key])
        }
    }

    It '<Backend> preserves validated raw arrays and rejects reserved parameters' -ForEach $writes {
        $command = $Backend -replace '^([^-]+)-', '$1-Purview'
        foreach ($key in 'Raw', 'Identity', 'User', 'ExcludeServiceTypeHeader', 'TenantId', 'Confirm', 'AdditionalHeaders', 'RoleId') {
            { & $command @Arguments -Confirm:$false -AdditionalParameters @{ $key = 'override' } } | Should -Throw '*reserved*'
        }
        $fixture.Requests.Count | Should -Be 0
        $fixture.WriteReply = ConvertTo-Json -InputObject @($Record) -Compress
        $result = & $command @Arguments -Raw -Confirm:$false
        $result.GetType().IsArray | Should -BeTrue
        ConvertTo-Json -InputObject $result -Compress | Should -BeExactly $fixture.WriteReply
        $fixture.Requests[0].Parameters.Contains('Raw') | Should -BeFalse
    }

    It '<Backend> rejects malformed and contradictory acknowledgements before readback' -ForEach $writes {
        $command = $Backend -replace '^([^-]+)-', '$1-Purview'
        $valid = ConvertTo-Json -InputObject $Record -Compress
        $invalid = ConvertTo-Json -InputObject $Conflict -Compress
        $modes = @(@{}, @{ Raw = $true })
        if ($Backend -notlike 'Remove-*') { $modes += @{ PassThru = $true } }
        foreach ($mode in $modes) {
            foreach ($reply in @(
                'null', '{}', '[]', '{"value":[]}', "{`"value`":$valid}", "[$invalid]", "[$valid,$valid]",
                "{`"Role`":`"outer`",`"value`":[$valid]}", "{`"ErrorMessage`":`"failed`",`"value`":[$valid]}"
            )) {
                $fixture.WriteReply = $reply
                { & $command @Arguments @mode -Confirm:$false } | Should -Throw
            }
        }
        $fixture.Requests.Where({ $_.Command -like 'Get-*' }).Count | Should -Be 0
    }

    It '<Backend> confirms the requested settings and target through <Getter>' -ForEach $returning {
        $command = $Backend -replace '^([^-]+)-', '$1-Purview'
        { & $command @Arguments -Raw -PassThru } | Should -Throw '*-Raw cannot be combined*'
        $fixture.Requests.Count | Should -Be 0
        $fixture.WriteReply = ConvertTo-Json -InputObject @($Record)
        $confirmed = $Record.Clone()
        foreach ($key in $Arguments.Keys) {
            if ($key -ne 'Identity') { $confirmed[$key] = $Arguments[$key] }
        }
        $confirmed.Marker = 'readback'
        $fixture.ReadReplies.Enqueue('[]')
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($confirmed) } -Depth 5
        (& $command @Arguments -TenantId selected -PassThru).Marker | Should -Be 'readback'
        $fixture.Requests.Command | Should -Be @($Backend, $Getter, $Getter)
        $fixture.Requests[2].Parameters | Should -BeNullOrEmpty
        $fixture.Requests[2].Uri.AbsolutePath | Should -Be '/apiproxy/admin/Beta/selected/InvokeCommand'
        $fixture.DefaultRead = ConvertTo-Json -InputObject @($Conflict)
        { & $command @Arguments -PassThru } | Should -Throw '*could not confirm*'
    }

    It '<Getter> rejects invalid envelopes and outer ownership before emitting output' -ForEach $reads {
        $command = $Getter -replace '^Get-', 'Get-Purview'
        if ($Getter -eq 'Get-TransportConfig') { $command = 'Get-PurviewTransportJournalingConfig' }
        $valid = '{"Name":"Pilot","VoicemailJournalingEnabled":false,"AuditDisabled":false}'
        foreach ($reply in @(
            "{`"value`":$valid}", "{`"PolicyId`":`"outer`",`"value`":[$valid]}",
            "{`"ErrorData`":{`"message`":`"failed`"},`"value`":[$valid]}", "[$valid,42]", "[$valid,$valid]"
        )) {
            $fixture.DefaultRead = $reply
            foreach ($raw in $false, $true) {
                { & $command -Raw:$raw } | Should -Throw
            }
        }
        $fixture.DefaultRead = "[$valid]"
        $raw = & $command -Raw
        $raw.GetType().IsArray | Should -BeTrue
        $raw[0].Name | Should -Be 'Pilot'
        $request = $fixture.Requests[-1]
        $request.Command | Should -BeExactly $Getter
        $request.Page | Should -BeExactly $Page
        $request.Referer | Should -BeExactly "https://purview.microsoft.com$Path"
        if ($Ucc) { $request.ServiceType | Should -BeExactly 'Ucc' }
        else {
            $request.ServiceType | Should -BeNullOrEmpty
            $request.SessionServiceType | Should -BeNullOrEmpty
        }
    }

    It 'reads the singleton journaling configuration with typed settings' {
        $fixture.DefaultRead = '{"value":[{"JournalingReportNdrTo":"reports@example.test","VoicemailJournalingEnabled":false}]}'
        $record = Get-PurviewTransportJournalingConfig -TenantId selected
        $record.JournalingReportNdrTo | Should -BeExactly 'reports@example.test'
        $record.VoicemailJournalingEnabled | Should -BeFalse
        $fixture.Requests[0].Parameters | Should -BeNullOrEmpty
        $fixture.DefaultRead = '{"value":[{"VoicemailJournalingEnabled":"false"}]}'
        { Get-PurviewTransportJournalingConfig -Raw } | Should -Throw
    }

    It 'requires updates, a parent role, and nonblank identifiers' {
        { Set-PurviewOrganizationConfig -AdditionalParameters @{} -Raw } | Should -Throw '*at least one*'
        { Set-PurviewManagementRoleAssignment -Identity Pilot -PassThru } | Should -Throw '*at least one*'
        { New-PurviewManagementRole -Name Pilot -Parent '  ' } | Should -Throw
        (Get-Command New-PurviewManagementRole).Parameters.Parent.Attributes.Mandatory | Should -Contain $true
        foreach ($value in ' ', "bad`nvalue", "bad`t", "bad`0name") {
            { New-PurviewManagementRole -Name $value -Parent Reader } | Should -Throw
            { Set-PurviewManagementRoleAssignment -Identity $value -Enabled $false } | Should -Throw
            { Remove-PurviewManagementRole -Identity $value -Confirm:$false } | Should -Throw
            { Add-PurviewEDiscoveryCaseAdmin -User $value } | Should -Throw
            { Remove-PurviewEDiscoveryCaseAdmin -User $value -Confirm:$false } | Should -Throw
            { Get-PurviewEDiscoveryCaseAdmin -Identity $value } | Should -Throw
        }
        $fixture.Requests.Count | Should -Be 0
    }

    It 'accepts additional-only mutations and checks the values on readback' {
        $fixture.WriteReply = $fixture.DefaultRead = '{"value":[{"OrganizationId":"org","AuditDisabled":false,"Extra":true}]}'
        (Set-PurviewOrganizationConfig -AdditionalParameters @{ Extra = $true } -PassThru).Extra | Should -BeTrue
        $fixture.WriteReply = $fixture.DefaultRead = '{"value":[{"Name":"Pilot","Extra":"custom"}]}'
        (Set-PurviewManagementRoleAssignment Pilot -AdditionalParameters @{ Extra = 'custom' } -PassThru).Extra | Should -Be 'custom'
    }

    It 'uses stable IDs from role and assignment pipelines and preserves the rename target' {
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","RoleType":"Reader","RoleId":"r1"}]}'
        $fixture.WriteReply = $fixture.DefaultRead
        Get-PurviewManagementRole -RoleType reader -Identity pilot | Remove-PurviewManagementRole -Confirm:$false
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly 'r1'
        $fixture.ReadReplies.Enqueue('[{"Name":"Old","Id":"a1"}]')
        $fixture.DefaultRead = $fixture.WriteReply = '[{"Name":"New","Id":"a1","Enabled":false}]'
        $result = Get-PurviewManagementRoleAssignment | Set-PurviewManagementRoleAssignment -Name New -Enabled $false -PassThru
        $result.Name | Should -BeExactly 'New'
        $fixture.Requests[3].Parameters.Identity | Should -BeExactly 'a1'
        $fixture.Requests[3].Parameters.Name | Should -BeExactly 'New'
    }

    It 'validates the full administrator record and sends only the resolved user' {
        $fixture.DefaultRead = $fixture.WriteReply = '[{"UserId":"u1","UserPrincipalName":"user@example.test"}]'
        Get-PurviewEDiscoveryCaseAdmin -Identity user@example.test | Remove-PurviewEDiscoveryCaseAdmin -Confirm:$false
        $fixture.Requests[1].Parameters.User | Should -BeExactly 'u1'
        $fixture.Requests[1].Parameters.Contains('Identity') | Should -BeFalse
        [pscustomobject]@{ User = 'user@example.test' } | Add-PurviewEDiscoveryCaseAdmin
        $fixture.Requests[2].Parameters.User | Should -BeExactly 'user@example.test'
        foreach ($inputRecord in @(
            @{ User = "bad`n"; UserId = 'u1' }
            @{ User = 'bad@example.test'; Identity = 'user@example.test' }
            @{ User = 'user@example.test'; value = @(@{ User = 'other' }) }
            @{ value = @{ User = 'user@example.test' } }
            @{ ErrorMessage = 'failed'; User = 'user@example.test' }
        )) {
            { [pscustomobject]$inputRecord | Remove-PurviewEDiscoveryCaseAdmin -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Count | Should -Be 3
    }

    It 'rejects duplicate fallback identities and malformed late siblings before filtered pipeline writes' {
        foreach ($reply in @(
            '[{"Name":"Pilot"},{"Name":"PILOT","Guid":"assigned"}]'
            '[{"Name":"Pilot","Id":"assigned"},{"Identity":"pilot"}]'
            '[{"Name":"Pilot"},{"Identity":"bad\u0001","Id":"other"}]'
            '[{"Name":"Pilot"},{"Name":"bad\n","Id":"other"}]'
            '[{"Name":"Pilot"},{"Name":"Other","ErrorMessage":"failed"}]'
        )) {
            $fixture.DefaultRead = $reply
            { Get-PurviewManagementRole -Identity Pilot | Remove-PurviewManagementRole -Confirm:$false } | Should -Throw
            { Get-PurviewManagementRoleAssignment -Identity Pilot | Set-PurviewManagementRoleAssignment -Enabled $true } | Should -Throw
            { Get-PurviewEDiscoveryCaseAdmin -Identity Pilot | Remove-PurviewEDiscoveryCaseAdmin -Confirm:$false } | Should -Throw
        }
        $fixture.Requests.Where({ $_.Command -notlike 'Get-*' }).Count | Should -Be 0
    }

    It 'does not accept a new name, unrelated display name, or string boolean as proof of the write' {
        foreach ($pass in $false, $true) {
            $fixture.WriteReply = '[{"Name":"New","Guid":"22222222-2222-2222-2222-222222222222"}]'
            { Set-PurviewManagementRoleAssignment -Identity '11111111-1111-1111-1111-111111111111' -Name New -PassThru:$pass } | Should -Throw
            $fixture.WriteReply = '[{"Name":"Pilot","User":"SomeoneElse"}]'
            { Add-PurviewEDiscoveryCaseAdmin -User Pilot -PassThru:$pass } | Should -Throw
            $fixture.WriteReply = '[{"AuditDisabled":"false"}]'
            { Set-PurviewOrganizationConfig -AuditDisabled $false -PassThru:$pass } | Should -Throw
        }
        $fixture.Requests.Where({ $_.Command -like 'Get-*' }).Count | Should -Be 0
    }

    It 'rejects mismatched organization and role identifiers during readback' {
        $fixture.WriteReply = '[{"OrganizationId":"a","AuditDisabled":false}]'
        $fixture.DefaultRead = '[{"OrganizationId":"b","AuditDisabled":false}]'
        { Set-PurviewOrganizationConfig -AuditDisabled $false -PassThru } | Should -Throw '*could not confirm*'
        $fixture.WriteReply = '[{"Name":"Pilot","RoleId":"a"}]'
        $fixture.DefaultRead = '[{"Name":"Pilot","RoleId":"b","Parent":"Reader"}]'
        { New-PurviewManagementRole -Name Pilot -Parent Reader -PassThru } | Should -Throw '*could not confirm*'
    }

    It 'rejects malformed assignment <Field> across filtered getters, raw output and direct pipelines before any write' -ForEach @(
        @{ Field = 'User' }
        @{ Field = 'RoleAssignee' }
        @{ Field = 'RoleAssigneeName' }
    ) {
        $good = [pscustomobject]@{ Name = 'Pilot'; RoleAssignee = 'Reader' }
        foreach ($invalid in "bad`nuser", "bad`u{0085}", @('user'), @{ Name = 'user' }) {
            $bad = [pscustomobject]@{ Name = 'Other'; $Field = $invalid }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($good, $bad) } -Depth 5
            foreach ($filter in @{ Identity = 'Pilot' }, @{ Name = 'Pilot' }, @{ RoleAssignee = 'Reader' }) {
                { Get-PurviewManagementRoleAssignment @filter | Set-PurviewManagementRoleAssignment -Enabled $false } | Should -Throw '*assignment principal*'
            }
            { Get-PurviewManagementRoleAssignment -Raw } | Should -Throw '*assignment principal*'
            { $bad | Set-PurviewManagementRoleAssignment -Enabled $false } | Should -Throw '*assignment principal*'
            { $good, $bad | Set-PurviewManagementRoleAssignment -Enabled $false } | Should -Throw '*assignment principal*'
            { $good, $bad | Remove-PurviewManagementRoleAssignment -Confirm:$false } | Should -Throw '*assignment principal*'
            { Set-PurviewManagementRoleAssignment -Identity @{ value = @($good, $bad) } -Enabled $false } | Should -Throw '*assignment principal*'
        }
        $fixture.Requests.Where({ $_.Command -notlike 'Get-*' }).Count | Should -Be 0
    }

    It 'rejects malformed <Field> in assignment acknowledgements and anywhere in PassThru readback' -ForEach @(
        @{ Field = 'User' }
        @{ Field = 'RoleAssignee' }
        @{ Field = 'RoleAssigneeName' }
    ) {
        foreach ($invalid in "bad`tuser", @('user'), @{ Name = 'user' }) {
            $bad = @{ Name = 'Pilot'; Enabled = $true; $Field = $invalid }
            $fixture.WriteReply = ConvertTo-Json -InputObject @($bad) -Depth 5
            foreach ($mode in @{}, @{ Raw = $true }, @{ PassThru = $true }) {
                $fixture.Requests.Clear()
                { Set-PurviewManagementRoleAssignment Pilot -Enabled $true @mode } | Should -Throw '*write acknowledgement*'
                $fixture.Requests.Command | Should -Be @('Set-ManagementRoleAssignment')
            }
            $fixture.Requests.Clear()
            { Remove-PurviewManagementRoleAssignment Pilot -Confirm:$false } | Should -Throw '*write acknowledgement*'
            $fixture.Requests.Command | Should -Be @('Remove-ManagementRoleAssignment')

            $good = @{ Name = 'Pilot'; Enabled = $true }
            $fixture.WriteReply = ConvertTo-Json -InputObject @($good)
            foreach ($name in 'Pilot', 'Other') {
                $fixture.Requests.Clear()
                $bad.Name = $name
                $records = if ($name -eq 'Pilot') { $bad } else { $good, $bad }
                $fixture.DefaultRead = ConvertTo-Json -InputObject @($records) -Depth 5
                { Set-PurviewManagementRoleAssignment Pilot -Enabled $true -PassThru } | Should -Throw '*could not confirm*'
                $fixture.Requests.Command | Should -Be @('Set-ManagementRoleAssignment', 'Get-ManagementRoleAssignment')
            }
        }
    }

    It 'requires the requested canonical name even when the new role matches by <Field>' -ForEach @(
        @{ Field = 'RoleId'; Identifier = 'role-1' }
        @{ Field = 'Identity'; Identifier = '11111111-1111-1111-1111-111111111111' }
    ) {
        $role = @{ Name = 'RoleA'; Parent = 'Reader'; $Field = $Identifier }
        $fixture.WriteReply = ConvertTo-Json -InputObject @($role)
        foreach ($otherName in 'RoleB', $null, "Role`u{00ad}A") {
            $fixture.Requests.Clear()
            $role.Name = $otherName
            $fixture.DefaultRead = ConvertTo-Json -InputObject @(@{ Name = 'Unrelated' }, $role)
            { New-PurviewManagementRole -Name RoleA -Parent Reader -PassThru } | Should -Throw '*could not confirm*'
            $fixture.Requests.Where({ $_.Command -eq 'New-ManagementRole' }).Count | Should -Be 1
        }
        $role.Name = 'ROLEA'
        $fixture.DefaultRead = ConvertTo-Json -InputObject @($role)
        (New-PurviewManagementRole -Name RoleA -Parent Reader -PassThru).Name | Should -BeExactly 'ROLEA'
    }
}
