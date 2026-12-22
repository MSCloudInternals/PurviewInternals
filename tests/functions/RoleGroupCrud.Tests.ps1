[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery data and shares setup variables with tests.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The saturated PowerShell error history is the subject of a regression test.')]
param()

Describe 'Purview role group Admin commands' {
    BeforeDiscovery {
        $commands = @(
            @{ Backend = 'Get-RoleGroupMember'; Fields = @{ Identity = 'Pilot' } }
            @{ Backend = 'New-RoleGroup'; Fields = @{ Name = 'Pilot'; Roles = @('Audit', 'Review'); Members = @('Alice'); Description = 'Pilot group' }; Extras = @('Name', 'Roles', 'Members', 'Description'); Read = 'Get-RoleGroup' }
            @{ Backend = 'Set-RoleGroup'; Fields = @{ Description = '' }; Extras = @('Description'); Read = 'Get-RoleGroup' }
            @{ Backend = 'Remove-RoleGroup'; Fields = @{}; HighImpact = $true }
            @{ Backend = 'Add-RoleGroupMember'; Fields = @{ Member = ' Alice ' }; Extras = @('Member'); Read = 'Get-RoleGroupMember' }
            @{ Backend = 'Remove-RoleGroupMember'; Fields = @{ Member = 'Alice' }; Extras = @('Member'); HighImpact = $true }
            @{ Backend = 'Update-RoleGroupMember'; Fields = @{ Members = @('Alice', 'Bob') }; Extras = @('Members'); HighImpact = $true; Read = 'Get-RoleGroupMember' }
        )
        foreach ($row in $commands) {
            $verb, $noun = $row.Backend -split '-', 2
            $row.Command = "$verb-Purview$noun"
            $row.IsWrite = $verb -ne 'Get'
            $row.HasTarget = $row.IsWrite -and $verb -ne 'New'
        }
        $writes = $commands.Where({ $_.IsWrite })
        $targeted = $commands.Where({ $_.HasTarget })
        $readbacks = $commands.Where({ $_.Read })
        $groupReadbacks = $readbacks.Where({ $_.Read -eq 'Get-RoleGroup' })
        $memberReadbacks = $readbacks.Where({ $_.Read -eq 'Get-RoleGroupMember' })
        $reserved = foreach ($row in $writes.Where({ $_.Extras })) {
            foreach ($reservedName in $row.Extras + @('Identity', 'TenantId', 'CmdletName', 'AdditionalHeaders', 'Confirm')) {
                $row + @{ Reserved = $reservedName }
            }
        }
    }
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:roleGroupOriginalConnection = @{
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
        $responseContentType = 'application/json'
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = $responseContentType }; Content = $reply }
        } -ModuleName PurviewInternals


        $arguments = if ($Fields) { $Fields.Clone() } else { @{} }
        if ($HasTarget) { $arguments.Identity = 'Pilot' }
        if ($IsWrite) { $arguments.Confirm = $false }
        $guid = '11111111-1111-1111-1111-111111111111'
        $otherGuid = '22222222-2222-2222-2222-222222222222'
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:roleGroupOriginalConnection.Session
            $script:purviewPortalConnection = $script:roleGroupOriginalConnection.Connection
            $script:purviewPortalHeaders = $script:roleGroupOriginalConnection.Headers
            $script:purviewDisconnectEpoch = $script:roleGroupOriginalConnection.Epoch
            $script:purviewConnectionRevision = $script:roleGroupOriginalConnection.Revision
            Remove-Variable roleGroupOriginalConnection -Scope Script
        }
    }

    It '<Command> sends the Ucc wire contract' -ForEach $commands {
        $expected = $arguments.Clone()
        if (-not $HighImpact) { $expected.Remove('Confirm') }
        if ($Backend -eq 'Add-RoleGroupMember') { $expected.Member = 'Alice' }
        if ($Extras) {
            $arguments.AdditionalParameters = @{ PilotFlag = $true }
            $expected.PilotFlag = $true
        }

        & $Command @arguments -TenantId 'override' | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Backend -and $sent.Parameters.Count -eq $expected.Count -and
                @($expected.psbase.Keys.Where({
                    $sent.Parameters.psbase.Keys -cnotcontains $_ -or
                        (ConvertTo-Json -InputObject $sent.Parameters[$_] -Compress) -cne
                        (ConvertTo-Json -InputObject $expected[$_] -Compress)
                })).Count -eq 0 -and
                $Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/override/InvokeCommand' -and
                $Headers['x-tid'] -eq 'override' -and $Headers['x-servicetype'] -eq 'Ucc' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
                $Headers['x-clientpage'] -eq 'purviewpermissions@permission' -and
                $Headers['Referer'] -eq 'https://purview.microsoft.com/settings/purviewpermissions'
        }
    }

    It '<Command> rejects reserved additional parameter <Reserved>' -ForEach $reserved {
        { & $Command @arguments -AdditionalParameters @{ $Reserved.ToLowerInvariant() = 'override' } } |
            Should -Throw '*reserved parameter name*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'requires an actual change on Set' {
        { Set-PurviewRoleGroup Pilot -AdditionalParameters @{} -PassThru } | Should -Throw '*at least one update*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects whitespace in <Command> -<Field>' -ForEach @(
        @{ Command = 'New-PurviewRoleGroup'; Invalid = @{ Name = 'Pilot'; Roles = @('Audit', ' ') }; Field = 'Roles' }
        @{ Command = 'New-PurviewRoleGroup'; Invalid = @{ Name = 'Pilot'; Members = @('Alice', ' ') }; Field = 'Members' }
        @{ Command = 'Add-PurviewRoleGroupMember'; Invalid = @{ Identity = 'Pilot'; Member = ' ' }; Field = 'Member' }
        @{ Command = 'Remove-PurviewRoleGroupMember'; Invalid = @{ Identity = 'Pilot'; Member = ' ' }; Field = 'Member' }
        @{ Command = 'Update-PurviewRoleGroupMember'; Invalid = @{ Identity = 'Pilot'; Members = @('Alice', ' ') }; Field = 'Members' }
    ) {
        $invalidArguments = $Invalid
        { & $Command @invalidArguments -Confirm:$false } | Should -Throw '*nonblank*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'sends an explicit empty array to clear all members' {
        Update-PurviewRoleGroupMember Pilot -Members @() -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput.Parameters
            $sent.Members -is [array] -and $sent.Members.Count -eq 0 -and -not $sent.Confirm
        }
    }

    It '<Command> makes no write or readback request under WhatIf' -ForEach $writes {
        if ($Read) { $arguments.PassThru = $true }
        & $Command @arguments -WhatIf | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> binds identity strings and resolves whole pipeline records' -ForEach $targeted {
        'Pilot' | & $Command @Fields -Confirm:$false
        $record = @{ Keys = 'shadow'; Name = 'Pilot'; Identity = 'friendly'; RoleGroupId = $guid }
        $record | & $Command @Fields -Confirm:$false
        @{ Keys = 'shadow'; ResultData = (ConvertTo-Json -InputObject @($record) -Compress) } |
            & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq 'Pilot'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $guid
        }
    }

    It '<Command> rejects ambiguous native and encoded pipeline envelopes' -ForEach $targeted {
        $records = @(@{ Name = 'Pilot' })
        $json = '[{"Name":"Pilot"}]'
        foreach ($inputRecord in @(
            @{ Keys = 'shadow'; value = $records; RoleGroupId = $guid }
            @{ Name = 'Pilot'; ResultData = $json }
            @{ RoleId = $guid; value = $records }
            [pscustomobject]@{ value = $records; ResultData = $records }
            [pscustomobject]@{ value = $json; ResultData = $json }
        )) {
            { $inputRecord | & $Command @Fields -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> uses the RoleId projected by Get-PurviewRoleGroup' -ForEach $targeted {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            [pscustomobject]@{
                DisplayName = 'Pilot'
                RoleIdentifier = [pscustomobject]@{ Name = 'Pilot'; RoleId = $guid }
            }
        } -ModuleName PurviewInternals

        Get-PurviewRoleGroup | & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $guid
        }
    }

    It 'rejects duplicate encoded names without losing history to the decoder error' {
        $originalErrors = $global:Error.ToArray()
        try {
            $global:Error.Clear()
            foreach ($number in 1..256) {
                Write-Error "entry$number" -ErrorAction SilentlyContinue
            }
            $previousErrors = $global:Error.ToArray()
            try {
                @{ ResultData = '[{"Name":"Pilot","Name":"private-duplicate-value"}]' } |
                    Remove-PurviewRoleGroup -Confirm:$false
                throw 'The duplicate name was accepted.'
            }
            catch {
                $_.Exception.Message | Should -BeExactly 'A compliance response envelope could not be decoded.'
            }
            $global:Error.Count | Should -Be 256
            for ($index = 1; $index -lt 256; $index++) {
                [object]::ReferenceEquals($global:Error[$index], $previousErrors[$index - 1]) | Should -BeTrue
            }
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects escaped duplicate properties and case variants before membership replacement' -ForEach @(
        @{ Encoded = '[{"RoleGroupId":"First","Role\u0047roupId":"Other"}]' }
        @{ Encoded = '[{"RoleGroupId":"First","rolegroupid":"Other"}]' }
    ) {
        { @{ value = $Encoded } | Update-PurviewRoleGroupMember -Members @() -Confirm:$false } |
            Should -Throw '*compliance response envelope could not be decoded*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> stops on active tenant drift with an explicit TenantId' -ForEach $writes {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'changed-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        if ($Read) { $arguments.PassThru = $true }
        { & $Command @arguments -TenantId 'override' } | Should -Throw '*active Purview portal connection changed*request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> redacts nested Admin API errors' -ForEach $commands {
        $reply = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"Message\":\"private-service-detail\"}}]}]"}'
        $caughtError = { & $Command @arguments } | Should -Throw "Purview reported that $Backend failed." -PassThru
        ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'binds Get identity by pipeline property and preserves raw singleton and empty arrays' {
        $reply = '[{"Name":"Alice"}]'
        $result = [pscustomobject]@{ Name = 'Pilot' } | Get-PurviewRoleGroupMember -Raw
        $result | Should -HaveCount 1
        $result -is [array] | Should -BeTrue
        $result[0].Name | Should -BeExactly 'Alice'
        $reply = '[]'
        $result = Get-PurviewRoleGroupMember Pilot -Raw
        $result -is [array] | Should -BeTrue
        $result | Should -HaveCount 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq 'Pilot'
        }
    }

    It 'validates the entire Get result and skips empty records and bracketed scalars' {
        $reply = '{"value":[null,"","   ",{},{"ResultData":" "},"[draft]","[NaN]","[1,]","{pending}",{"Name":"Alice"}]}'
        $originalErrors = $global:Error.ToArray()
        try {
            $global:Error.Clear()
            foreach ($number in 1..256) {
                Write-Error "entry$number" -ErrorAction SilentlyContinue
            }
            $global:Error.Count | Should -Be 256
            $previousErrors = $global:Error.ToArray()

            $records = @(Get-PurviewRoleGroupMember Pilot)
            $records | Should -HaveCount 1
            $records[0].Name | Should -BeExactly 'Alice'
            (Get-PurviewRoleGroupMember Pilot -Raw).value | Should -HaveCount 10
            $global:Error.Count | Should -Be 256
            for ($index = 0; $index -lt $previousErrors.Count; $index++) {
                [object]::ReferenceEquals($global:Error[$index], $previousErrors[$index]) | Should -BeTrue
            }
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
    }

    It 'rejects an ambiguous Get result before emitting any records' -ForEach @(
        @{ Field = 'Name' }
        @{ Field = 'RoleGroupId' }
        @{ Field = 'RoleId' }
    ) {
        $reply = '[{"Name":"Alice"},{"' + $Field + '":"Ambiguous","ResultData":"[{}]"}]'
        $records = [System.Collections.Generic.List[object]]::new()
        { Get-PurviewRoleGroupMember Pilot | ForEach-Object { $records.Add($_) } } |
            Should -Throw '*Ambiguous compliance response*'
        $records | Should -HaveCount 0
        { Get-PurviewRoleGroupMember Pilot -Raw } | Should -Throw '*Ambiguous compliance response*'
    }

    It 'rejects malformed JSON in Get with Raw=<Raw> and content type <MediaType>' -ForEach @(
        @{ Raw = $false; MediaType = 'application/json'; InvalidBody = '{"value":[{"Name":"private-parser-detail"}' }
        @{ Raw = $true; MediaType = 'text/plain'; InvalidBody = '[{"Name":"private-parser-detail"}' }
        @{ Raw = $true; MediaType = 'application/problem+json'; InvalidBody = 'private-parser-detail' }
    ) {
        $reply = $InvalidBody
        $responseContentType = $MediaType
        $caughtError = { Get-PurviewRoleGroupMember Pilot -Raw:$Raw } |
            Should -Throw 'Purview admin InvokeCommand request failed for Get-RoleGroupMember.' -PassThru
        $caughtError.Exception.InnerException | Should -BeNullOrEmpty
        ($global:Error | Out-String) | Should -Not -Match 'private-parser-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    Context 'PassThru' {
        BeforeEach {
            $readbackReply = '{"value":[]}'
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
            } -ModuleName PurviewInternals -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -in 'Get-RoleGroup', 'Get-RoleGroupMember'
            }
        }

        It '<Command> verifies a unique Admin role group on the explicit tenant' -ForEach $groupReadbacks {
            $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; Guid = $guid }) } -Compress
            $readbackReply = $reply
            $result = & $Command @arguments -PassThru -TenantId 'override'
            $result.Name | Should -BeExactly 'Pilot'
            $result.Guid | Should -BeExactly $guid
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -ceq $Read -and $sent.Parameters.Identity -ceq 'Pilot' -and $Headers['x-tid'] -ceq 'override'
            }
        }

        It '<Command> rejects a different assigned GUID after three read attempts' -ForEach $groupReadbacks {
            $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; Guid = $guid }) } -Compress
            $readbackReply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; Guid = $otherGuid }) } -Compress
            { & $Command @arguments -PassThru } | Should -Throw '*PassThru could not confirm a unique record*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
            Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 2
        }

        It '<Command> rejects duplicate matches immediately' -ForEach $groupReadbacks {
            $readbackReply = '{"value":[{"Name":"Pilot"},{"Name":"Pilot"}]}'
            { & $Command @arguments -PassThru } | Should -Throw '*PassThru could not confirm a unique record*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        }

        It 'rejects a write acknowledgment that conflicts with the pipeline identity' {
            $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; Guid = $otherGuid }) } -Compress
            { @{ Name = 'Pilot'; Guid = $guid } | Set-PurviewRoleGroup -Description 'updated' -PassThru } |
                Should -Throw '*PassThru could not confirm a unique record*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        }

        It 'rejects a conflicting RoleId in the write acknowledgement' {
            $reply = ConvertTo-Json -InputObject @{ value = @(@{ Name = 'Pilot'; RoleId = $otherGuid }) } -Compress
            { @{ Name = 'Pilot'; RoleId = $guid } | Set-PurviewRoleGroup -Description 'updated' -PassThru } |
                Should -Throw '*PassThru could not confirm a unique record*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        }

        It 'preserves opaque <Field> evidence and rejects contradictions in <Phase>' -ForEach @(
            @{ Field = 'ImmutableId'; Phase = 'acknowledgement' }
            @{ Field = 'ImmutableIdentity'; Phase = 'acknowledgement' }
            @{ Field = 'ImmutableId'; Phase = 'readback' }
            @{ Field = 'ImmutableIdentity'; Phase = 'readback' }
        ) {
            $pipelineRecord = @{ Name = 'Pilot'; Guid = $guid; $Field = 'imm-A' }
            $conflictingRecord = @{ Name = 'Pilot'; Guid = $guid; $Field = 'imm-B' }
            $readbackReply = ConvertTo-Json -InputObject @{ value = @($conflictingRecord) } -Compress
            $reply = if ($Phase -eq 'acknowledgement') {
                $readbackReply
            }
            else {
                '{"value":[]}'
            }

            { $pipelineRecord | Set-PurviewRoleGroup -Description 'updated' -PassThru } |
                Should -Throw '*PassThru could not confirm a unique record*'
            $expectedCalls = if ($Phase -eq 'acknowledgement') { 1 } else { 4 }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $expectedCalls
        }

        It 'accepts a readback with matching opaque ImmutableIdentity' {
            $pipelineRecord = @{ Name = 'Pilot'; ImmutableIdentity = 'imm-A' }
            $readbackReply = ConvertTo-Json -InputObject @{ value = @($pipelineRecord) } -Compress
            $result = $pipelineRecord | Set-PurviewRoleGroup -Description 'updated' -PassThru
            $result.ImmutableIdentity | Should -BeExactly 'imm-A'
        }

        It '<Command> reads the group membership once after the write' -ForEach $memberReadbacks {
            $readbackReply = '{"ResultData":[{"Name":"Alice"},{"Name":"Bob"}]}'
            $result = & $Command @arguments -PassThru -TenantId 'override'
            $result.Name | Should -Be @('Alice', 'Bob')
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body).CmdletInput
                $sent.CmdletName -ceq $Read -and $sent.Parameters.Identity -ceq 'Pilot' -and $Headers['x-tid'] -ceq 'override'
            }
        }

        It '<Command> rejects conflicting membership envelopes' -ForEach $memberReadbacks {
            $readbackReply = '{"value":[{"Name":"Alice"}],"ResultData":"[{\"Name\":\"Bob\"}]"}'
            { & $Command @arguments -PassThru } | Should -Throw '*Ambiguous compliance response*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        }

        It '<Command> rejects malformed readback after a single write' -ForEach $memberReadbacks {
            $readbackReply = '{"value":[{"Name":"private-readback-detail"}'
            $caughtError = { & $Command @arguments -PassThru } |
                Should -Throw 'Purview admin InvokeCommand request failed for Get-RoleGroupMember.' -PassThru
            $caughtError.Exception.InnerException | Should -BeNullOrEmpty
            ($global:Error | Out-String) | Should -Not -Match 'private-readback-detail'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        }
    }
}
