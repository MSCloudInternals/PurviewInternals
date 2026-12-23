[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery variables as test data.')]
param()

Describe 'Wave 16A audit, SIT rule package, role assignment policy, and retention event writes' {
    BeforeDiscovery {
        $audit = @{ Resource = 'AdminAuditLogConfig'; Backend = 'AdminAuditLogConfig'; Path = '/audit'; Page = 'Audit'; Exchange = $true }
        $sit = @{ Resource = 'DlpSensitiveInformationTypeRulePackage'; Backend = 'DlpSensitiveInformationTypeRulePackage'; Path = '/dataclassification/classifiers'; Page = 'Classifiers' }
        $role = @{ Resource = 'RoleAssignmentPolicy'; Backend = 'RoleAssignmentPolicy'; Path = '/permissions'; Page = 'Permissions'; Exchange = $true }
        $eventRoute = @{ Resource = 'RetentionEvent'; Backend = 'ComplianceRetentionEvent'; Path = '/recordsmanagement/events'; Page = 'RecordsManagement' }
        $auditSettings = @{ UnifiedAuditLogIngestionEnabled = $false; AdminAuditLogEnabled = $true; AdminAuditLogAgeLimit = '30.00:00:00' }
        $fileArguments = @{ FileData = [byte[]](0, 1, 255) }
        $writes = @(
            ($audit + @{ Verb = 'Set'; Arguments = $auditSettings; ReadCommand = 'Get-AdminAuditLogConfig' })
            ($sit + @{ Verb = 'New'; Arguments = $fileArguments; ReadCommand = 'Get-DlpSensitiveInformationTypeRulePackage' })
            ($sit + @{ Verb = 'Set'; Arguments = $fileArguments; ReadCommand = 'Get-DlpSensitiveInformationTypeRulePackage' })
            ($sit + @{ Verb = 'Remove'; Arguments = @{ Name = 'Pilot' }; PipelineArguments = @{} })
            ($role + @{ Verb = 'New'; Arguments = @{ Name = 'Pilot'; Description = 'Created'; Roles = [string[]]@('Reader'); IsDefault = $false }; ReadCommand = 'Get-RoleAssignmentPolicy' })
            ($role + @{ Verb = 'Set'; Arguments = @{ Name = 'Pilot'; IsDefault = $false }; PipelineArguments = @{ IsDefault = $false }; ReadCommand = 'Get-RoleAssignmentPolicy' })
            ($role + @{ Verb = 'Remove'; Arguments = @{ Name = 'Pilot' }; PipelineArguments = @{} })
            ($eventRoute + @{ Verb = 'New'; Arguments = @{ Name = 'Pilot'; EventType = 'Departure'; EventDateTime = [datetime]'2026-12-23T12:00:00Z'; AssetIdQuery = 'asset-1' }; ReadCommand = 'Get-RetentionEvent' })
            ($eventRoute + @{ Verb = 'Remove'; Arguments = @{ Name = 'Pilot' }; PipelineArguments = @{} })
        )
        $pipelineWrites = @($writes.Where({ $_.ContainsKey('PipelineArguments') }))
        $filterablePipelineWrites = @($pipelineWrites.Where({ $_.Resource -ne 'RetentionEvent' }))
        $returningWrites = @($writes.Where({ $_.ContainsKey('ReadCommand') }))
        $fileWrites = @($writes.Where({ $_.Arguments.ContainsKey('FileData') }))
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
            $script:wave16aConnection = @{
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
            $inputCommand = if ($Method -eq 'GET' -and $Uri.AbsolutePath -eq '/apiproxy/di/find/RetentionEvent') {
                @{ CmdletName = 'Get-RetentionEvent' }
            }
            else {
                ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            }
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
            $script:purviewPortalSession = $script:wave16aConnection.Session
            $script:purviewPortalConnection = $script:wave16aConnection.Connection
            $script:purviewPortalHeaders = $script:wave16aConnection.Headers
            Remove-Variable wave16aConnection -Scope Script
        }
    }

    It '<Verb>-<Resource> honors WhatIf and sends the correct route and typed parameters' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        $expectedImpact = if ($Verb -eq 'Remove') { 'High' } else { 'Medium' }
        (Get-Command $command).ScriptBlock.Attributes.ConfirmImpact | Should -Be $expectedImpact
        if ($Resource -eq 'AdminAuditLogConfig') {
            $fixture.WriteReply = ConvertTo-Json -InputObject $Arguments -Compress
        }
        & $command @Arguments -WhatIf
        $fixture.Requests.Count | Should -Be 0

        @(& $command @Arguments -TenantId 'selected-tenant' -Confirm:$false).Count | Should -Be 0
        $fixture.Requests.Count | Should -Be 1
        $request = $fixture.Requests[0]
        $request.Command | Should -BeExactly "$Verb-$Backend"
        $request.Method | Should -BeExactly 'Post'
        $request.Uri.AbsolutePath | Should -BeExactly '/apiproxy/admin/Beta/selected-tenant/InvokeCommand'
        $request.Page | Should -BeExactly $Page
        $request.Referer | Should -BeExactly "https://purview.microsoft.com$Path"
        if ($Exchange) {
            $request.ServiceType | Should -BeNullOrEmpty
            $request.SessionServiceType | Should -BeNullOrEmpty
        }
        else {
            $request.ServiceType | Should -BeExactly 'Ucc'
        }
        foreach ($key in $Arguments.Keys) {
            switch ($key) {
                'FileData' { $request.Parameters.FileData | Should -BeExactly 'AAH/' }
                'Name' {
                    $targetField = if ($Verb -eq 'New') { 'Name' } else { 'Identity' }
                    $request.Parameters[$targetField] | Should -BeExactly 'Pilot'
                }
                'Roles' {
                    $request.Parameters.Roles.GetType().IsArray | Should -BeTrue
                    $request.Parameters.Roles[0] | Should -BeExactly 'Reader'
                }
                'EventDateTime' {
                    ([datetime]$request.Parameters.EventDateTime).ToUniversalTime() | Should -Be ($Arguments.EventDateTime.ToUniversalTime())
                }
                default { $request.Parameters[$key] | Should -Be $Arguments[$key] }
            }
        }
    }

    It 'rejects empty updates and reserved or duplicate names before the write' {
        { Set-PurviewAdminAuditLogConfig -AdditionalParameters @{} } | Should -Throw '*at least one update parameter*'
        { Set-PurviewRoleAssignmentPolicy -Name Pilot } | Should -Throw '*at least one update parameter*'
        { Set-PurviewAdminAuditLogConfig -AdminAuditLogEnabled $false -AdditionalParameters @{ adminauditlogenabled = $true } } |
            Should -Throw '*duplicate or reserved*'
        { Set-PurviewAdminAuditLogConfig -AdditionalParameters @{ ExcludeServiceTypeHeader = $false } } | Should -Throw '*duplicate or reserved*'
        { New-PurviewRoleAssignmentPolicy -Name Pilot -AdditionalParameters @{ ExchangeObjectId = 'other' } } |
            Should -Throw '*duplicate or reserved*'
        { New-PurviewRetentionEvent -Name Pilot -EventType Departure -AdditionalParameters @{ RetentionEventId = 'other' } } |
            Should -Throw '*duplicate or reserved*'
        $fixture.Requests.Count | Should -Be 0
    }

    It '<Verb>-<Resource> rejects empty file data before dispatch' -ForEach $fileWrites {
        $command = "$Verb-Purview$Resource"
        { & $command -FileData ([byte[]]@()) } | Should -Throw '*FileData must contain a rule package*'
        { & $command @Arguments -AdditionalParameters @{ filedata = 'overriding-bytes' } } | Should -Throw '*duplicate or reserved*'
        $fixture.Requests.Count | Should -Be 0
    }

    It '<Verb>-<Resource> detects active tenant drift even with an explicit tenant' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        $fixture.DriftCommand = "$Verb-$Backend"
        { & $command @Arguments -TenantId 'selected-tenant' -Confirm:$false } | Should -Throw '*connection*changed*'
        $fixture.Requests.Count | Should -Be 1
    }

    It '<Verb>-<Resource> verifies the write acknowledgement even without PassThru' -ForEach $writes {
        $command = "$Verb-Purview$Resource"
        foreach ($reply in @(
                '{"Name":"Pilot","Guid":["other"]}'
                '{"Name":"Pilot","Guid":{"Value":"other"}}'
                '{"Policy":"outer","value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]}'
                '{"ResultData":[{"Name":"Pilot","error":{"innererror":{"message":"fixture-private"}}}]}'
                '[]'
            )) {
            $fixture.WriteReply = $reply
            $caught = { & $command @Arguments -Confirm:$false } | Should -Throw -PassThru
            $caught.ToString() | Should -Not -Match 'fixture-private'
        }
        $fixture.Requests.Count | Should -Be 5
    }

    It '<Verb>-<Resource> waits for a unique readback and verifies it by the third attempt' -ForEach $returningWrites {
        $command = "$Verb-Purview$Resource"
        $record = if ($Resource -eq 'AdminAuditLogConfig') {
            $Arguments + @{ Identity = 'AuditConfig' }
        }
        else {
            @{ Name = 'Pilot'; ExchangeObjectId = 'assigned-1' }
        }
        $fixture.WriteReply = ConvertTo-Json -InputObject @{ value = @($record) } -Compress
        $fixture.ReadReplies.Enqueue('[]')
        $fixture.ReadReplies.Enqueue('{"ResultData":[]}')
        $fixture.ReadReplies.Enqueue((ConvertTo-Json -InputObject @{ ResultData = @($record) } -Compress))
        $result = & $command @Arguments -PassThru -TenantId 'selected-tenant' -Confirm:$false
        if ($Resource -eq 'AdminAuditLogConfig') {
            $result.UnifiedAuditLogIngestionEnabled | Should -BeFalse
            $result.AdminAuditLogEnabled | Should -BeTrue
            $result.AdminAuditLogAgeLimit | Should -BeExactly '30.00:00:00'
        }
        else {
            $result.ExchangeObjectId | Should -BeExactly 'assigned-1'
        }
        $fixture.Requests.Count | Should -Be 4
        foreach ($request in $fixture.Requests[1..3]) {
            $request.Command | Should -BeExactly $ReadCommand
            if ($Exchange) {
                $request.ServiceType | Should -BeNullOrEmpty
                $request.SessionServiceType | Should -BeNullOrEmpty
            }
        }
    }

    It '<Verb>-<Resource> bounds missing readbacks to three attempts' -ForEach $returningWrites {
        $command = "$Verb-Purview$Resource"
        if ($Resource -eq 'AdminAuditLogConfig') {
            $fixture.WriteReply = ConvertTo-Json -InputObject $Arguments -Compress
        }
        { & $command @Arguments -PassThru -Confirm:$false } | Should -Throw '*PassThru could not confirm*'
        $fixture.Requests.Count | Should -Be 4
    }

    It '<Verb>-<Resource> stops on malformed readback and redacts server error data' -ForEach $returningWrites {
        $command = "$Verb-Purview$Resource"
        $record = if ($Resource -eq 'AdminAuditLogConfig') {
            $fixture.WriteReply = ConvertTo-Json -InputObject $Arguments -Compress
            $Arguments.Clone()
        }
        else {
            @{ Name = 'Pilot'; ExchangeObjectId = 'assigned-1' }
        }
        $record.ErrorData = @{ ErrorMessage = 'fixture-private' }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ ResultData = @($record) } -Depth 5 -Compress
        $caught = { & $command @Arguments -PassThru -Confirm:$false } | Should -Throw -PassThru
        $caught.ToString() | Should -Match 'PassThru could not confirm'
        $caught.ToString() | Should -Not -Match 'fixture-private'
        $fixture.Requests.Count | Should -Be 2
    }

    It 'verifies audit readback shape, typed values, and identities' -ForEach @(
        @{ Reply = '{"Identity":"AuditConfig"}' }
        @{ Reply = '{"Identity":"AuditConfig","AdminAuditLogEnabled":"false"}' }
        @{ Reply = '{"Identity":"AuditConfig","AdminAuditLogEnabled":true}' }
        @{ Reply = '{"Identity":"OtherConfig","AdminAuditLogEnabled":false}' }
        @{ Reply = '{"Identity":["AuditConfig"],"AdminAuditLogEnabled":false}' }
        @{ Reply = '{"Identity":"OtherConfig","ResultData":[{"Identity":"AuditConfig","AdminAuditLogEnabled":false}]}' }
        @{ Reply = '{"value":[{"Identity":"AuditConfig","AdminAuditLogEnabled":false},{"Identity":"AuditConfig","AdminAuditLogEnabled":false}]}' }
    ) {
        $fixture.WriteReply = '{"Identity":"AuditConfig","AdminAuditLogEnabled":false}'
        $fixture.DefaultRead = $Reply
        { Set-PurviewAdminAuditLogConfig -AdminAuditLogEnabled $false -PassThru } | Should -Throw '*PassThru could not confirm*'
        $fixture.Requests.Count | Should -Be 2
    }

    It '<Verb>-<Resource> prefers an opaque assigned identifier from Get or a native envelope' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $reply = '{"ResultData":[{"Name":"Pilot","Identity":"display-id","ExchangeObjectId":"assigned-1"}]}'
        $fixture.DefaultRead = $reply
        & $getter | & $command @PipelineArguments -Confirm:$false
        & $command -InputObject (ConvertFrom-Json -InputObject $reply -AsHashtable) @PipelineArguments -Confirm:$false
        $writesOnly = @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' }))
        $writesOnly.Count | Should -Be 2
        $writesOnly[0].Parameters.Identity | Should -BeExactly 'assigned-1'
        $writesOnly[1].Parameters.Identity | Should -BeExactly 'assigned-1'
    }

    It '<Verb>-<Resource> sends zero writes for malformed or ambiguous getter collections and native envelopes' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        foreach ($reply in @(
                '{"value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"},{"Name":"Other","Guid":["bad"]}]}'
                '{"value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"},{"Name":"Other","Guid":{"Value":"bad"}}]}'
                '{"value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"},{"Name":"Other","Guid":"assigned-1"}]}'
                '{"Role":"outer","ResultData":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]}'
                '{"value":[{"Name":"Pilot"},{"Name":"Other","ErrorData":{"ErrorMessage":"fixture-private"}}]}'
            )) {
            $fixture.DefaultRead = $reply
            $caught = { & $getter | & $command @PipelineArguments -Confirm:$false } | Should -Throw -PassThru
            $caught.ToString() | Should -Not -Match 'fixture-private'
            $caught = { & $command -InputObject (ConvertFrom-Json -InputObject $reply -AsHashtable) @PipelineArguments -Confirm:$false } |
                Should -Throw -PassThru
            $caught.ToString() | Should -Not -Match 'fixture-private'
        }
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It '<Verb>-<Resource> requires the explicit GUID in the assigned identifiers' -ForEach $pipelineWrites {
        $command = "$Verb-Purview$Resource"
        $target = '73e87f2e-9045-48aa-980f-1f1bc62d149b'
        $fixture.WriteReply = '{"Name":"' + $target + '","Guid":"1e610fa2-9727-48d6-9aa7-80af049b9828"}'
        { & $command -Identity $target @PipelineArguments -Confirm:$false } | Should -Throw '*acknowledgement did not match*'
        if ($Verb -eq 'Set') {
            { & $command -Identity $target @PipelineArguments -PassThru -Confirm:$false } | Should -Throw '*acknowledgement did not match*'
            $fixture.Requests.Count | Should -Be 2
        }
        $fixture.WriteReply = '{"Name":"Pilot","ExchangeObjectId":"' + $target + '"}'
        & $command -Identity $target @PipelineArguments -Confirm:$false
        $fixture.Requests[-1].Parameters.Identity | Should -BeExactly $target
    }

    It '<Verb>-<Resource> pipelines only records whose assigned identifiers match the GUID filter' -ForEach $filterablePipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $target = '73e87f2e-9045-48aa-980f-1f1bc62d149b'
        $decoy = @{ Name = $target; DisplayName = $target; Guid = '1e610fa2-9727-48d6-9aa7-80af049b9828' }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($decoy) } -Compress
        & $getter -Identity $target | & $command @PipelineArguments -Confirm:$false
        $fixture.Requests.Count | Should -Be 1
        $fixture.Requests[0].Command | Should -BeExactly "Get-$Backend"

        $match = @{ Name = 'North'; ExchangeObjectId = $target }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($decoy, $match) } -Compress
        $fixture.WriteReply = ConvertTo-Json -InputObject $match -Compress
        & $getter -Identity "{$target}" | & $command @PipelineArguments -Confirm:$false
        $fixture.Requests.Count | Should -Be 3
        $fixture.Requests[-1].Command | Should -BeExactly "$Verb-$Backend"
        $fixture.Requests[-1].Parameters.Identity | Should -BeExactly $target
    }

    It '<Verb>-<Resource> rejects a fallback Name shared with an assigned record in either order' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        $records = @(@{ Name = 'North'; ExchangeObjectId = 'opaque-71' }, @{ Name = 'north' })
        for ($order = 0; $order -lt 2; $order++) {
            $envelope = @{ value = $records }
            $fixture.DefaultRead = ConvertTo-Json -InputObject $envelope -Compress
            { & $getter | & $command @PipelineArguments -Confirm:$false } | Should -Throw '*fallback identity matches another record*'
            { & $command -InputObject $envelope @PipelineArguments -Confirm:$false } | Should -Throw '*fallback identity matches another record*'
            { & $command -InputObject $records @PipelineArguments -Confirm:$false } | Should -Throw '*fallback identity matches another record*'
            [array]::Reverse($records)
        }
        $fixture.Requests.Count | Should -Be 2
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It '<Verb>-<Resource> rejects identifiers containing control characters before any write' -ForEach $pipelineWrites {
        $getter = "Get-Purview$Resource"
        $command = "$Verb-Purview$Resource"
        foreach ($character in [char]0, [char]31, [char]127) {
            $badId = "opaque${character}71"
            $records = @(@{ Name = 'North'; ExchangeObjectId = 'opaque-71' }, @{ Name = 'South'; ExchangeObjectId = $badId })
            $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = $records } -Compress
            { & $getter | & $command @PipelineArguments -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
            { & $command -InputObject @{ value = $records } @PipelineArguments -Confirm:$false } | Should -Throw '*invalid assigned identifier*'
            { & $command -Identity $badId @PipelineArguments -Confirm:$false } | Should -Throw '*Supply a name or an assigned identity*'
        }
        $fixture.Requests.Count | Should -Be 3
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It 'rejects a hidden <Location> error before getter output or readback and redacts the marker' -ForEach @(
        @{ Location = 'error.innererror'; Payload = '{"Details":{"error":{"innererror":{"message":"fixture-private"}}}}' }
        @{ Location = 'Errors array'; Payload = '{"Metadata":{"Errors":[{"ErrorMessage":"fixture-private"}]}}' }
        @{ Location = 'details array'; Payload = '{"Metadata":{"details":[{"message":"fixture-private"}]}}' }
    ) {
        $badRecord = ConvertFrom-Json -InputObject $Payload -AsHashtable
        $badRecord.Name = 'South'
        $badRecord.RulePackageId = 'opaque-72'
        $records = @(@{ Name = 'North'; RulePackageId = 'opaque-71' }, $badRecord)
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ ResultData = @{ value = $records } } -Depth 10 -Compress
        $caught = { Get-PurviewDlpSensitiveInformationTypeRulePackage | Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false } |
            Should -Throw -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        $caught = { Get-PurviewDlpSensitiveInformationTypeRulePackage -Raw } | Should -Throw -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        $caught = { Remove-PurviewDlpSensitiveInformationTypeRulePackage -InputObject @{ value = $records } -Confirm:$false } |
            Should -Throw -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        $fixture.Requests.Count | Should -Be 2
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0

        $fixture.WriteReply = '{"Identity":"AuditConfig","AdminAuditLogEnabled":false}'
        $auditRecord = (ConvertFrom-Json -InputObject $fixture.WriteReply -AsHashtable) + (ConvertFrom-Json -InputObject $Payload -AsHashtable)
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($auditRecord) } -Depth 10 -Compress
        $caught = { Set-PurviewAdminAuditLogConfig -AdminAuditLogEnabled $false -PassThru } |
            Should -Throw '*PassThru could not confirm*' -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        $fixture.Requests.Count | Should -Be 4
        $fixture.Requests[-1].Command | Should -BeExactly 'Get-AdminAuditLogConfig'
    }

    It 'preserves nested rule package envelopes and empty error placeholders for normal, Raw, and PassThru reads' {
        $fixture.DefaultRead = '{"ResultData":{"value":[{"Name":"Pilot","RulePackageId":"opaque-71","Metadata":{"error":null,"Errors":[],"innererror":{},"details":[{"message":"","code":null}]}}]}}'
        (Get-PurviewDlpSensitiveInformationTypeRulePackage -Identity 'opaque-71').Name | Should -BeExactly 'Pilot'
        $raw = Get-PurviewDlpSensitiveInformationTypeRulePackage -Raw
        (ConvertTo-Json -InputObject $raw -Depth 10 -Compress) | Should -BeExactly $fixture.DefaultRead
        $fixture.WriteReply = '{"Name":"Pilot","RulePackageId":"opaque-71"}'
        (New-PurviewDlpSensitiveInformationTypeRulePackage -FileData ([byte[]]@(1)) -PassThru).RulePackageId | Should -BeExactly 'opaque-71'
        $fixture.Requests.Count | Should -Be 4
    }

    Context 'SIT package records with empty wire names' {
        BeforeEach {
            $builtIn = @{
                Identity = $null
                Name = ''
                Publisher = 'Microsoft Corporation'
                RuleCollectionName = 'Microsoft Rule Package'
            }
            $custom = @{
                Identity = 'FFO.extest.microsoft.com/Microsoft Exchange Hosted Organizations/ShareMyLabs/5DA58D7A-9DB0-4A0B-AE58-9C74EFD66D31'
                Name = ''
                Publisher = 'Share My Labs'
                RuleCollectionName = 'Microsoft.SCCManaged.CustomRulePack'
            }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @($builtIn, $custom) -Compress
        }

        It 'returns both packages, filters by collection name, and preserves the raw array' {
            $records = @(Get-PurviewDlpSensitiveInformationTypeRulePackage)
            $records.RuleCollectionName | Should -Be @($builtIn.RuleCollectionName, $custom.RuleCollectionName)
            $records[1].Identity | Should -BeExactly $custom.Identity
            $filtered = @(Get-PurviewDlpSensitiveInformationTypeRulePackage -Identity 'Microsoft Rule Package')
            $filtered | Should -HaveCount 1
            $filtered[0].Publisher | Should -BeExactly 'Microsoft Corporation'

            $raw = @(Get-PurviewDlpSensitiveInformationTypeRulePackage -Raw)
            $raw | Should -HaveCount 1
            (ConvertTo-Json -InputObject $raw[0] -Compress) | Should -BeExactly $fixture.DefaultRead
            $fixture.Requests.Count | Should -Be 3
        }

        It 'uses the custom DN and the built-in collection name in Get to Remove pipelines' {
            $fixture.WriteReply = ConvertTo-Json -InputObject $custom -Compress
            Get-PurviewDlpSensitiveInformationTypeRulePackage -Publisher 'Share My Labs' |
                Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false
            $fixture.Requests[1].Parameters.Identity | Should -BeExactly $custom.Identity

            $fixture.WriteReply = ConvertTo-Json -InputObject $builtIn -Compress
            Get-PurviewDlpSensitiveInformationTypeRulePackage -Identity 'Microsoft Rule Package' |
                Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false
            $fixture.Requests[3].Parameters.Identity | Should -BeExactly $builtIn.RuleCollectionName
            $fixture.Requests.Count | Should -Be 4
        }

        It 'prefers RulePackageId over other identifiers and the DN' {
            $custom.RulePackageId = 'package-71'
            $custom.Guid = '1e610fa2-9727-48d6-9aa7-80af049b9828'
            $fixture.DefaultRead = ConvertTo-Json -InputObject @($builtIn, $custom) -Compress
            $fixture.WriteReply = ConvertTo-Json -InputObject $custom -Compress
            Get-PurviewDlpSensitiveInformationTypeRulePackage -Publisher 'Share My Labs' |
                Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false
            $fixture.Requests[1].Parameters.Identity | Should -BeExactly 'package-71'
        }

        It '<Verb> verifies PassThru using the custom DN or a collection-name-only acknowledgement' -ForEach @(
            @{ Verb = 'New' }
            @{ Verb = 'Set' }
        ) {
            $command = "$Verb-PurviewDlpSensitiveInformationTypeRulePackage"
            $fixture.WriteReply = ConvertTo-Json -InputObject $custom -Compress
            (& $command -FileData ([byte[]]@(1)) -PassThru).Identity | Should -BeExactly $custom.Identity

            $fixture.WriteReply = ConvertTo-Json -InputObject @{ Name = ''; RuleCollectionName = $custom.RuleCollectionName } -Compress
            (& $command -FileData ([byte[]]@(1)) -PassThru).Identity | Should -BeExactly $custom.Identity
            $fixture.Requests.Count | Should -Be 4
        }

        It 'requires a matching assigned identifier when the acknowledgement contains one' {
            $fixture.WriteReply = ConvertTo-Json -InputObject $custom -Compress
            $other = @{ Name = ''; RuleCollectionName = $custom.RuleCollectionName; ExchangeObjectId = 'unrelated-package' }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @($builtIn, $other) -Compress
            { Set-PurviewDlpSensitiveInformationTypeRulePackage -FileData ([byte[]]@(1)) -PassThru } |
                Should -Throw '*PassThru could not confirm a unique record*'
            $fixture.Requests.Count | Should -Be 4
        }

        It 'requires a collection-name match when the acknowledgement contains only that fallback' {
            $fixture.WriteReply = ConvertTo-Json -InputObject @{ Name = ''; RuleCollectionName = $custom.RuleCollectionName } -Compress
            $other = @{ Name = ''; RulePackageId = $custom.RuleCollectionName }
            $fixture.DefaultRead = ConvertTo-Json -InputObject @($builtIn, $other) -Compress
            { New-PurviewDlpSensitiveInformationTypeRulePackage -FileData ([byte[]]@(1)) -PassThru } |
                Should -Throw '*PassThru could not confirm a unique record*'
            $fixture.Requests.Count | Should -Be 4
        }
    }

    It 'rejects duplicate package names when a record falls back to <Field> in either order' -ForEach @(
        @{ Field = 'Identity'; Fallback = @{ Name = 'North'; Identity = 'North' } }
        @{ Field = 'RuleCollectionName'; Fallback = @{ Identity = $null; Name = ''; RuleCollectionName = 'North' } }
    ) {
        $records = @(@{ Name = 'North'; ExchangeObjectId = 'opaque-71' }, $Fallback)
        for ($order = 0; $order -lt 2; $order++) {
            $envelope = @{ value = $records }
            $fixture.DefaultRead = ConvertTo-Json -InputObject $envelope -Compress
            { Get-PurviewDlpSensitiveInformationTypeRulePackage | Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false } |
                Should -Throw '*fallback identity matches another record*'
            { Remove-PurviewDlpSensitiveInformationTypeRulePackage -InputObject $envelope -Confirm:$false } |
                Should -Throw '*fallback identity matches another record*'
            [array]::Reverse($records)
        }
        $fixture.Requests.Count | Should -Be 2
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It '<Verb> PassThru rejects an unrelated assigned identifier despite matching display aliases' -ForEach @(
        @{ Verb = 'New' }
        @{ Verb = 'Set' }
    ) {
        $command = "$Verb-PurviewDlpSensitiveInformationTypeRulePackage"
        $fixture.WriteReply = '{"Name":"North","Identity":"North","RulePackageId":"opaque-71"}'
        $fixture.DefaultRead = '{"Name":"North","Identity":"North","ExchangeObjectId":"unrelated-package"}'
        { & $command -FileData ([byte[]]@(1)) -PassThru } | Should -Throw '*PassThru could not confirm a unique record*'
        $fixture.Requests.Count | Should -Be 4
        @($fixture.Requests.Where({ $_.Command -like 'Get-*' })).Count | Should -Be 3
    }

    It 'selects the assigned GUID when a different package uses that GUID as its collection name' {
        $guid = '73e87f2e-9045-48aa-980f-1f1bc62d149b'
        $owner = @{ Name = ''; RuleCollectionName = 'North'; Guid = $guid }
        $decoy = @{ Name = ''; RuleCollectionName = $guid; Guid = '1e610fa2-9727-48d6-9aa7-80af049b9828' }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($decoy, $owner) } -Compress
        $fixture.WriteReply = ConvertTo-Json -InputObject $owner -Compress
        $selected = @(Get-PurviewDlpSensitiveInformationTypeRulePackage -Identity $guid)
        $selected | Should -HaveCount 1
        $selected[0].RuleCollectionName | Should -BeExactly 'North'
        $selected | Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false
        $fixture.Requests.Count | Should -Be 2
        $fixture.Requests[1].Parameters.Identity | Should -BeExactly $guid
    }

    It 'reads a large numeric rule package promptly and still checks mixed collections for nested errors' {
        $record = @{
            Name = 'Pilot'
            RulePackageId = 'opaque-71'
            SerializedClassificationRuleCollection = [int[]]::new(50000)
        }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 8 -Compress
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        $result = Get-PurviewDlpSensitiveInformationTypeRulePackage
        $timer.Stop()
        Write-Information ('SIT getter processed 50,000 JSON integers in {0:N0} ms.' -f $timer.Elapsed.TotalMilliseconds) -InformationAction Continue
        $timer.Elapsed.TotalSeconds | Should -BeLessThan 5
        $result.RulePackageId | Should -BeExactly 'opaque-71'
        $result.SerializedClassificationRuleCollection.Count | Should -Be 50000

        $record.SerializedClassificationRuleCollection = @($record.SerializedClassificationRuleCollection) +
            @{ Metadata = @{ innererror = @{ message = 'fixture-private' } } }
        $fixture.DefaultRead = ConvertTo-Json -InputObject @{ value = @($record) } -Depth 8 -Compress
        $caught = { Get-PurviewDlpSensitiveInformationTypeRulePackage } |
            Should -Throw '*Purview reported that Get-DlpSensitiveInformationTypeRulePackage failed*' -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        $fixture.Requests.Count | Should -Be 2
    }

    It 'rejects a scalar ResultData competing with <Shape> value in getter and native envelopes' -ForEach @(
        @{ Shape = 'an array'; Reply = '{"value":[{"Name":"North","RulePackageId":"opaque-71"}],"ResultData":"fixture-private"}' }
        @{ Shape = 'an encoded array'; Reply = '{"value":"[{\"Name\":\"North\",\"RulePackageId\":\"opaque-71\"}]","ResultData":"fixture-private"}' }
        @{ Shape = 'a scalar without a record'; Reply = '{"value":42,"ResultData":"fixture-private"}' }
    ) {
        $fixture.DefaultRead = $Reply
        $caught = { Get-PurviewDlpSensitiveInformationTypeRulePackage | Remove-PurviewDlpSensitiveInformationTypeRulePackage -Confirm:$false } |
            Should -Throw '*Ambiguous*' -PassThru
        ($caught | Out-String) | Should -Not -Match 'fixture-private'
        { Get-PurviewDlpSensitiveInformationTypeRulePackage -Raw } | Should -Throw '*Ambiguous*'
        $record = ConvertFrom-Json -InputObject $Reply -AsHashtable
        { Remove-PurviewDlpSensitiveInformationTypeRulePackage -InputObject $record -Confirm:$false } | Should -Throw '*Ambiguous*'
        $fixture.Requests.Count | Should -Be 2
        @($fixture.Requests.Where({ $_.Command -notlike 'Get-*' })).Count | Should -Be 0
    }

    It 'accepts a name-only acknowledgement for a package imported by file' {
        $fixture.WriteReply = '{"Name":"Pilot"}'
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","RulePackageId":"package-1"}]}'
        (New-PurviewDlpSensitiveInformationTypeRulePackage -FileData ([byte[]]@(1)) -PassThru).RulePackageId |
            Should -BeExactly 'package-1'
    }

    It 'rejects a readback that puts the requested GUID only in the policy name' {
        $target = '73e87f2e-9045-48aa-980f-1f1bc62d149b'
        $fixture.WriteReply = '{"Guid":"' + $target + '"}'
        $fixture.DefaultRead = '{"Name":"' + $target + '","Guid":"1e610fa2-9727-48d6-9aa7-80af049b9828"}'
        { Set-PurviewRoleAssignmentPolicy -Identity $target -IsDefault $false -PassThru } |
            Should -Throw '*PassThru could not confirm*'
        $fixture.Requests.Count | Should -Be 4
    }

    It 'detects drift during a readback with an explicit tenant' {
        $fixture.DriftCommand = 'Get-RoleAssignmentPolicy'
        $fixture.DefaultRead = '{"value":[{"Name":"Pilot","ExchangeObjectId":"assigned-1"}]}'
        { New-PurviewRoleAssignmentPolicy -Name Pilot -TenantId 'selected-tenant' -PassThru } | Should -Throw '*connection*changed*'
        $fixture.Requests.Count | Should -Be 2
    }
}
