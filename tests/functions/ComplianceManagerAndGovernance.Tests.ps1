[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery variables as test data.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseLiteralInitializerForHashtable', '', Justification = 'The duplicate-key fixture needs an ordinal comparer to retain case variants.')]
param()

Describe 'Wave 13A Compliance Manager and governance cmdlets' {
    BeforeDiscovery {
        $proxyGetters = @(
            @{
                Command = 'Get-PurviewComplianceManagerAssessment'; Collection = 'Assessments'; PageSize = 100; MaxPageSize = 500
                Filters = @{ Name = 'pilot'; RegulationName = 'standard'; GroupName = 'research' }
                Json = '[{"name":"Pilot","regulationName":"Standard","groupName":"Research","value":"keep"},{"name":"Pilot","regulationName":"Standard","groupName":"Other"},{"name":"Pilot Extra","regulationName":"Standard","groupName":"Research"}]'
                Wildcard = @{ Name = 'Pil*' }
            }
            @{
                Command = 'Get-PurviewComplianceManagerImprovementAction'; Collection = 'ImprovementActions'; PageSize = 500; MaxPageSize = 1000
                Filters = @{ Title = 'pilot'; ServiceName = 'exchange'; ActionStatus = 'open' }
                Json = '[{"Title":"Pilot","ServiceName":"Exchange","ActionStatus":"Open","value":"keep"},{"Title":"Pilot","ServiceName":"Exchange","ActionStatus":"Closed"},{"Title":"Pilot Extra","ServiceName":"Exchange","ActionStatus":"Open"}]'
                Wildcard = @{ Title = 'Pil*' }
            }
        )
        $adminGetters = @(
            @{
                Backend = 'Get-CaseHoldRule'; Page = 'eDiscovery'; Path = '/ediscovery'; Ucc = $true
                Filter = @{ Identity = 'rule-1'; Policy = 'policy-1' }
                Json = '{"value":[{"RuleId":"Rule-1","Name":"Pilot","PolicyName":"Policy","PolicyId":"Policy-1"},{"RuleId":"Rule-2","Name":"Other","PolicyId":"Policy-1"}]}'
            }
            @{
                Backend = 'Get-DeviceTenantPolicy'; Page = 'InformationProtection'; Path = '/informationprotection'; Ucc = $true
                Filter = @{ Name = 'pilot' }; Json = '{"value":[{"Name":"Pilot"},{"Name":"Other"}]}'
            }
            @{
                Backend = 'Get-DeviceConfigurationPolicy'; Page = 'InformationProtection'; Path = '/informationprotection'; Ucc = $true
                Filter = @{ Identity = 'config-1' }; Json = '{"value":[{"Identity":"Config-1","Name":"Pilot"},{"Name":"Other"}]}'
            }
            @{
                Backend = 'Get-ManagementRoleAssignment'; Page = 'Permissions'; Path = '/permissions'; Ucc = $false
                Filter = @{ Role = 'reader'; RoleAssignee = 'team' }
                Json = '{"value":[{"Name":"Pilot","Role":"Reader","RoleAssigneeName":"Team"},{"Name":"Other","Role":"Reader","RoleAssignee":"Other"}]}'
            }
            @{
                Backend = 'Get-RoleAssignmentPolicy'; Page = 'Permissions'; Path = '/permissions'; Ucc = $false
                Filter = @{ Name = 'pilot' }; Json = '{"value":[{"Name":"Pilot"},{"Name":"Other"}]}'
            }
        )
        $allGetters = @($proxyGetters.Command) + @($adminGetters.Backend -replace '^Get-', 'Get-Purview')
        $rawTests = foreach ($command in $allGetters) {
            @{ Command = $command; RawJson = '[]'; ExpectedCount = 0 }
            $oneRecord = if ($command -like '*ImprovementAction') { '[{"title":"Pilot"}]' } else { '[{"Name":"Pilot"}]' }
            @{ Command = $command; RawJson = $oneRecord; ExpectedCount = 1 }
        }
        $nestedErrors = @(
            '{"error":{"innererror":{"message":"fixture-private"}}}'
            '{"error":{"details":[{"code":"bad","message":"fixture-private"}]}}'
        )
        $nestedGetterTests = foreach ($command in $allGetters) {
            $valid = if ($command -like '*ImprovementAction') { '{"title":"Pilot"}' } else { '{"Name":"Pilot"}' }
            foreach ($errorJson in $nestedErrors) {
                @{ Command = $command; Shape = 'direct'; ErrorJson = $errorJson }
                @{ Command = $command; Shape = 'late value'; ErrorJson = '{"value":[' + $valid + ',' + $errorJson + ']}' }
                @{ Command = $command; Shape = 'late ResultData'; ErrorJson = '{"ResultData":[' + $valid + ',' + $errorJson + ']}' }
                @{ Command = $command; Shape = 'encoded ResultData'; ErrorJson = ConvertTo-Json -Compress -InputObject @{ ResultData = "[$valid,$errorJson]" } }
            }
        }
        $nestedSetterTests = foreach ($errorJson in $nestedErrors) {
            $valid = '{"VoicemailJournalingEnabled":false}'
            @{ Shape = 'direct'; ErrorJson = $errorJson }
            @{ Shape = 'late value'; ErrorJson = '{"value":[' + $valid + ',' + $errorJson + ']}' }
            @{ Shape = 'late ResultData'; ErrorJson = '{"ResultData":[' + $valid + ',' + $errorJson + ']}' }
            @{ Shape = 'encoded ResultData'; ErrorJson = ConvertTo-Json -Compress -InputObject @{ ResultData = "[$valid,$errorJson]" } }
        }
        $transportEnvelopeTests = foreach ($identityField in 'Identity', 'Id', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Name') {
            foreach ($shape in 'value', 'ResultData', 'encoded ResultData') {
                foreach ($nestedIdentity in 'absent', 'matches write') {
                    $writeRecord = @{ $identityField = 'alpha' }
                    $configuration = @{ VoicemailJournalingEnabled = $false }
                    if ($nestedIdentity -eq 'matches write') {
                        $configuration[$identityField] = $writeRecord[$identityField]
                    }
                    $envelope = @{ $identityField = 'fixture-private-beta' }
                    if ($shape -eq 'encoded ResultData') {
                        $envelope.ResultData = ConvertTo-Json -InputObject @($configuration) -Compress
                    }
                    else {
                        $envelope[$shape] = @($configuration)
                    }
                    @{
                        IdentityField = $identityField
                        Shape = $shape
                        NestedIdentity = $nestedIdentity
                        WriteJson = ConvertTo-Json -InputObject $writeRecord -Compress
                        ReadJson = ConvertTo-Json -InputObject $envelope -Compress
                    }
                }
            }
        }
        $unrecognizedTests = foreach ($command in $allGetters) {
            $valid = if ($command -like '*ImprovementAction') { '{"title":"Pilot"}' } else { '{"Name":"Pilot"}' }
            foreach ($bad in '{"value":"fixture-private"}', '{"unexpected":"fixture-private"}') {
                @{ Command = $command; Shape = 'direct'; InvalidJson = $bad }
                @{ Command = $command; Shape = 'late'; InvalidJson = '{"value":[' + $valid + ',' + $bad + ']}' }
            }
        }
        $invalidTests = foreach ($command in @($allGetters[0], $allGetters[-1])) {
            foreach ($json in @(
                    '{"value":[{"Name":"Pilot"}],"ResultData":[{"Name":"fixture-private"}]}',
                    '{"value":[{"Name":"Pilot"},"fixture-private"]}',
                    '[{"Name":"Pilot"},{"value":[{"Name":"fixture-private"}]}]',
                    '{"ResultData":"fixture-private"}',
                    '{"ErrorData":{"ErrorMessage":"fixture-private"},"value":null}',
                    '{"value":[],"value":[{"Name":"fixture-private"}]}',
                    '{"value":[{"Name":"fixture-private"}]'
                )) {
                @{ Command = $command; InvalidJson = $json }
            }
        }
    }

    BeforeEach {
        $fixture = @{
            Response = '[]'
            StatusCode = 200
            Reads = 0
            Connection = [pscustomobject]@{ TenantId = 'offline-tenant' }
            SessionServiceTypes = [System.Collections.Generic.List[string]]::new()
        }
        InModuleScope PurviewInternals -Parameters @{ Connection = $fixture.Connection } {
            $script:wave13Connection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Headers['x-servicetype'] = 'inherited'
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture-token', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = $Connection
            $script:purviewPortalHeaders = @{}
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest {
            $fixture.SessionServiceTypes.Add($WebSession.Headers['x-servicetype'])
            if ($fixture.CaptureHeaders) {
                # The transport restores the session and clears temporary headers after dispatch.
                $fixture.DispatchedHeaders = ConvertTo-Json -InputObject @($Headers, $WebSession.Headers) -Compress
            }
            @{ StatusCode = $fixture.StatusCode; Headers = @{ 'Content-Type' = 'application/json' }; Content = $fixture.Response }
        } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave13Connection.Session
            $script:purviewPortalConnection = $script:wave13Connection.Connection
            $script:purviewPortalHeaders = $script:wave13Connection.Headers
            Remove-Variable wave13Connection -Scope Script
        }
    }

    Context 'Improvement action work list' {
        BeforeEach {
            $actions = @(1..3 | ForEach-Object {
                @{
                    id = "10000000-0000-0000-0000-00000000000$_"
                    title = "Action $_"
                    serviceName = 'Office'
                    actionStatus = 'Open'
                    AssignedTo = [guid]::Empty.ToString()
                    evidenceLinks = @('PRIVATE')
                }
            })
            $actions[0].actionStatus = 'Closed'
        }

        It 'filters by assessment and status before the cap without dispatching the assessment ID' {
            $fixture.CaptureHeaders = $true
            $target = [guid]::NewGuid()
            $other = [guid]::NewGuid()
            $actions[0].AssessmentDetails = @(@{ AssessmentId = $target.ToString() })
            $actions[1].AssessmentDetails = @(@{ AssessmentId = $other.ToString() }, @{ AssessmentId = $target.ToString('B'); Notes = 'PRIVATE' })
            $actions[2].AssessmentDetails = @(@{ AssessmentId = $target.ToString('N') })
            $fixture.Response = ConvertTo-Json -InputObject $actions -Depth 6
            $list = Get-PurviewComplianceManagerImprovementAction -ForAssessment $target -WorkListSize 1 -ActionStatus Open
            $list.ResponseCount | Should -Be 3
            $list.MatchedCount | Should -Be 2
            $list.OmittedCount | Should -Be 1
            $list.Records[0].Id | Should -BeExactly $actions[1].id
            $privateIds = "$target|$other|$($target.ToString('N'))|$($other.ToString('N'))"
            $list | ConvertTo-Json -Depth 6 | Should -Not -Match "Assessment|PRIVATE|$privateIds"
            $fixture.DispatchedHeaders | Should -Not -BeNullOrEmpty
            $fixture.DispatchedHeaders | Should -Not -Match $privateIds
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
                "$Uri $Body" -notmatch $privateIds -and
                    ($Body | ConvertFrom-Json).PSObject.Properties.Name -eq 'pageSize' -and
                    @((ConvertFrom-Json $Body).PSObject.Properties).Count -eq 1
            }
            $one = Get-PurviewComplianceManagerImprovementAction -ForAssessment $other -WorkListSize 3
            $one.MatchedCount | Should -Be 1
            $one.Records[0].Id | Should -BeExactly $actions[1].id
        }

        It 'returns no matches for an unlinked assessment and accepts empty link arrays' {
            foreach ($action in $actions) { $action.AssessmentDetails = @() }
            $fixture.Response = ConvertTo-Json -InputObject $actions -Depth 6
            $list = Get-PurviewComplianceManagerImprovementAction -ForAssessment ([guid]::NewGuid()) -WorkListSize 1
            $list.ResponseCount | Should -Be 3
            $list.MatchedCount | Should -Be 0
            $list.OmittedCount | Should -Be 0
            $list.Records.Count | Should -Be 0
        }

        It 'rejects invalid assessment arguments before dispatch' {
            { Get-PurviewComplianceManagerImprovementAction -ForAssessment ([guid]::NewGuid()) } | Should -Throw '*WorkListSize*'
            { Get-PurviewComplianceManagerImprovementAction -WorkListSize 1 -ForAssessment ([guid]::Empty) } | Should -Throw '*nonzero*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'rejects <problem> in a filtered-out action only when checking assessment links' -ForEach @(
            'missing links', 'scalar link', 'null link', 'nested link', 'array ID', 'zero ID', 'invalid ID', 'duplicate ID'
        ).ForEach({ @{ problem = $_ } }) {
            $id = [guid]::NewGuid()
            foreach ($action in $actions) { $action.AssessmentDetails = @(@{ AssessmentId = $id.ToString() }) }
            $last = $actions[2]
            switch ($problem) {
                'missing links' { $last.Remove('AssessmentDetails') }
                'scalar link' { $last.AssessmentDetails = $last.AssessmentDetails[0] }
                'null link' { $last.AssessmentDetails = @($null) }
                'nested link' { $last.AssessmentDetails = ,$last.AssessmentDetails }
                'array ID' { $last.AssessmentDetails[0].AssessmentId = @($id.ToString()) }
                'zero ID' { $last.AssessmentDetails[0].AssessmentId = [guid]::Empty.ToString() }
                'invalid ID' { $last.AssessmentDetails[0].AssessmentId = 'PRIVATE' }
                'duplicate ID' { $last.AssessmentDetails += @{ AssessmentId = $id.ToString('B') } }
            }
            $fixture.Response = ConvertTo-Json -InputObject $actions -Depth 6
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewComplianceManagerImprovementAction -ForAssessment $id -WorkListSize 1 -ActionStatus Closed |
                ForEach-Object { $seen.Add($_) } } | Should -Throw 'Invalid Compliance Manager assessment links.'
            $seen.Count | Should -Be 0
            (Get-PurviewComplianceManagerImprovementAction -WorkListSize 1).ResponseCount | Should -Be 3
        }

        It 'limits the projection after filtering and counts every match in one response' {
            $fixture.Response = ConvertTo-Json -InputObject $actions
            $list = Get-PurviewComplianceManagerImprovementAction -ActionStatus open -WorkListSize 1 -PageSize 1
            $list.ResponseCount | Should -Be 3
            $list.MatchedCount | Should -Be 2
            $list.OmittedCount | Should -Be 1
            $list.Records.GetType().IsArray | Should -BeTrue
            $list.Records.Count | Should -Be 1
            $list.Records[0].Id | Should -BeExactly $actions[1].id
            $list.Records[0].Title | Should -BeExactly 'Action 2'
            $list.Records[0].AssignedTo | Should -BeNullOrEmpty
            $list.Records[0].PSObject.Properties.Name | Should -Be @('Id','Title','ServiceName','ActionStatus','AssignedTo')
            $list | ConvertTo-Json -Depth 6 | Should -Not -Match 'PRIVATE'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        }

        It 'treats equivalent zero assignment GUIDs and absent assignments as null' {
            $actions[0].AssignedTo = [guid]::Empty.ToString('B')
            $actions[1].AssignedTo = [guid]::Empty.ToString('N')
            $actions[2].Remove('AssignedTo')
            $fixture.Response = ConvertTo-Json -InputObject $actions
            $list = Get-PurviewComplianceManagerImprovementAction -WorkListSize 3
            $list.Records.Count | Should -Be 3
            foreach ($row in $list.Records) {
                $row.AssignedTo | Should -BeNullOrEmpty
            }
        }

        It 'normalizes assigned IDs and preserves a singleton array' {
            $actions[0].AssignedTo = "{$($actions[1].id)}"
            $fixture.Response = ConvertTo-Json -InputObject @($actions[0])
            $list = Get-PurviewComplianceManagerImprovementAction -WorkListSize 1000
            $list.Records[0].AssignedTo | Should -BeExactly $actions[1].id
            $list.OmittedCount | Should -Be 0
        }

        It 'returns an empty work list for an empty response' {
            $list = Get-PurviewComplianceManagerImprovementAction -WorkListSize 1
            $list.ResponseCount | Should -Be 0
            $list.Records.GetType().IsArray | Should -BeTrue
            $list.Records.Count | Should -Be 0
        }

        It 'rejects invalid bounds and raw combinations before dispatch' {
            { Get-PurviewComplianceManagerImprovementAction -WorkListSize 0 } | Should -Throw
            { Get-PurviewComplianceManagerImprovementAction -WorkListSize 1001 } | Should -Throw
            { Get-PurviewComplianceManagerImprovementAction -WorkListSize 1 -Raw } | Should -Throw
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'rejects <problem> even outside the selection without emitting a partial list' -ForEach @(
            'duplicate', 'missing ID', 'bad owner', 'bad status', 'empty title', 'bad service', 'singleton object', 'partial HTTP'
        ).ForEach({ @{ problem = $_ } }) {
            switch ($problem) {
                'duplicate' { $actions[2].id = "{$($actions[0].id)}" }
                'missing ID' { $actions[2].Remove('id') }
                'bad owner' { $actions[2].AssignedTo = 'PRIVATE' }
                'bad status' { $actions[2].actionStatus = @('Open') }
                'empty title' { $actions[2].title = ' ' }
                'bad service' { $actions[2].serviceName = 1 }
                'singleton object' { $actions = $actions[0] }
                'partial HTTP' { $fixture.StatusCode = 206 }
            }
            $fixture.Response = ConvertTo-Json -InputObject $actions
            $rows = [Collections.Generic.List[object]]::new()
            { Get-PurviewComplianceManagerImprovementAction -WorkListSize 1 -ActionStatus Closed |
                ForEach-Object { $rows.Add($_) } } | Should -Throw
            $rows.Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        }
    }

    It '<Command> POSTs the default and explicit page sizes and applies exact local filters' -ForEach $proxyGetters {
        $fixture.Response = $Json
        $records = @(& $Command @Filters -TenantId 'selected-tenant')
        $records.Count | Should -Be 1
        $records[0].value | Should -Be 'keep'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Uri.AbsoluteUri -eq "https://purview.microsoft.com/apiproxy/cpm/v1.0/$Collection/List" -and
            $Method -eq 'Post' -and $Headers.tenantid -eq 'selected-tenant' -and
            $Headers['x-tid'] -eq 'selected-tenant' -and $ContentType -eq 'application/json' -and
            ($Body | ConvertFrom-Json -AsHashtable).Count -eq 1 -and ($Body | ConvertFrom-Json).pageSize -eq $PageSize
        }

        @(& $Command @Wildcard -PageSize $MaxPageSize).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            ($Body | ConvertFrom-Json).pageSize -eq $MaxPageSize
        }
    }

    It '<Command> filters all returned rows when the service exceeds the requested size' -ForEach $proxyGetters {
        $fixture.Response = $Json
        $records = @(& $Command -PageSize 1)
        $records.Count | Should -Be 3
        $filter = if ($Collection -eq 'Assessments') { @{ GroupName = 'Other' } } else { @{ ActionStatus = 'Closed' } }
        $matchesFound = @(& $Command -PageSize 1 @filter)
        $matchesFound.Count | Should -Be 1
        $field = @($filter.Keys)[0]
        $matchesFound[0].$field | Should -BeExactly $filter[$field]
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            ($Body | ConvertFrom-Json).pageSize -eq 1
        }
    }

    It '<Command> rejects Raw with filters and invalid page sizes before dispatch' -ForEach $proxyGetters {
        foreach ($filter in $Filters.Keys) {
            $argument = @{ $filter = '' }
            { & $Command @argument -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        { & $Command -PageSize 0 } | Should -Throw
        { & $Command -PageSize ($MaxPageSize + 1) } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Backend> POSTs to the expected Admin route and applies local filters' -ForEach $adminGetters {
        $fixture.Response = $Json
        $command = $Backend -replace '^Get-', 'Get-Purview'
        $records = @(& $command @Filter -TenantId 'selected-tenant')
        $records.Count | Should -Be 1
        $records[0].Name | Should -Be 'Pilot'
        if (-not $Ucc) {
            $fixture.SessionServiceTypes[0] | Should -BeNullOrEmpty
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            $serviceHeaderMatches = if ($Ucc) {
                $Headers['x-servicetype'] -eq 'Ucc'
            }
            else {
                'x-servicetype' -notin $Headers.Keys
            }
            $Uri.AbsoluteUri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/selected-tenant/InvokeCommand' -and
            $Method -eq 'Post' -and $ContentType -eq 'application/json' -and $Headers['x-tid'] -eq 'selected-tenant' -and
            $Headers.Referer -eq "https://purview.microsoft.com$Path" -and $Headers['x-clientpage'] -eq $Page -and
            $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $serviceHeaderMatches -and
            $inputCommand.CmdletName -eq $Backend -and $inputCommand.Count -eq 1
        }
    }

    It '<Backend> rejects Raw with local filters before dispatch' -ForEach $adminGetters {
        $command = $Backend -replace '^Get-', 'Get-Purview'
        foreach ($filterName in (@('Identity', 'Name') + @($Filter.Keys) | Select-Object -Unique)) {
            $argument = @{ $filterName = 'x' }
            { & $command @argument -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Command> preserves a Raw array with <ExpectedCount> records' -ForEach $rawTests {
        $fixture.Response = $RawJson
        $wrapped = @(& $Command -Raw)
        $wrapped.Count | Should -Be 1
        ($wrapped[0] -is [object[]]) | Should -BeTrue
        $wrapped[0].Count | Should -Be $ExpectedCount
    }

    It 'preserves a direct scalar value field and unwraps ResultData' {
        $fixture.Response = '{"title":"Pilot","value":42}'
        (Get-PurviewComplianceManagerImprovementAction).value | Should -Be 42
        $fixture.Response = '{"ResultData":[{"Name":"Pilot","value":42}]}'
        (Get-PurviewComplianceManagerAssessment -Name pilot).value | Should -Be 42
        (Get-PurviewRoleAssignmentPolicy).value | Should -Be 42
    }

    It '<Command> rejects invalid responses atomically and redacts their contents' -ForEach $invalidTests {
        $fixture.Response = $InvalidJson
        foreach ($raw in $false, $true) {
            $emitted = [System.Collections.Generic.List[object]]::new()
            $caught = $null
            try {
                & $Command -Raw:$raw | ForEach-Object { $emitted.Add($_) }
            }
            catch {
                $caught = $_
            }
            $caught | Should -Not -BeNullOrEmpty
            $caught.ToString() | Should -Not -Match 'fixture-private'
            $emitted.Count | Should -Be 0
        }
    }

    It '<Command> rejects nested errors in <Shape> responses in both output modes' -ForEach $nestedGetterTests {
        $fixture.Response = $ErrorJson
        $expected = if ($Command -like 'Get-PurviewComplianceManager*') {
            'Purview reported a record collection error.'
        }
        else {
            "Purview reported that $($Command -replace '^Get-Purview', 'Get-') failed."
        }
        foreach ($raw in $false, $true) {
            $emitted = [System.Collections.Generic.List[object]]::new()
            { & $Command -Raw:$raw | ForEach-Object { $emitted.Add($_) } } | Should -Throw $expected
            $emitted.Count | Should -Be 0
        }
    }

    It 'ignores empty nested error placeholders' {
        $fixture.Response = '{"value":[{"Name":"Pilot","error":{"innererror":{"message":""},"details":[{"code":"","message":null}]},"ErrorData":{"ErrorMessage":""}}]}'
        (Get-PurviewComplianceManagerAssessment).Name | Should -Be 'Pilot'
        (Get-PurviewRoleAssignmentPolicy).Name | Should -Be 'Pilot'
    }

    It '<Command> rejects unrecognized <Shape> records in both output modes' -ForEach $unrecognizedTests {
        $fixture.Response = $InvalidJson
        foreach ($raw in $false, $true) {
            $emitted = [System.Collections.Generic.List[object]]::new()
            { & $Command -Raw:$raw | ForEach-Object { $emitted.Add($_) } } | Should -Throw 'Invalid record in the Purview collection response.'
            $emitted.Count | Should -Be 0
        }
    }

    It 'preserves improvement actions with a null scalar value, including in Raw arrays' -ForEach @(
        @{ Json = '{"title":"Pilot","value":null}'; IsArray = $false }
        @{ Json = '[{"title":"Pilot","value":null}]'; IsArray = $true }
    ) {
        $fixture.Response = $Json
        foreach ($options in @{}, @{ Title = 'pilot' }) {
            $records = @(Get-PurviewComplianceManagerImprovementAction @options)
            $records.Count | Should -Be 1
            $records[0].title | Should -Be 'Pilot'
            $records[0].PSObject.Properties['value'] | Should -Not -BeNullOrEmpty
            $records[0].value | Should -BeNullOrEmpty
        }
        $raw = Get-PurviewComplianceManagerImprovementAction -Raw
        ($raw -is [array]) | Should -Be $IsArray
        $raw.title | Should -Be 'Pilot'
    }

    It '<Command> matches date-shaped strings without normalizing them' -ForEach @(
        @{ Command = 'Get-PurviewComplianceManagerAssessment'; Field = 'Name' }
        @{ Command = 'Get-PurviewComplianceManagerImprovementAction'; Field = 'Title' }
    ) {
        $dateString = '2025-10-12T12:00:00Z'
        $otherDateString = '2025-10-12T12:00:00+00:00'
        $records = @(@{ $Field = $dateString }, @{ $Field = $otherDateString })
        $fixture.Response = ConvertTo-Json -InputObject $records -Compress
        $filter = @{ $Field = $dateString }
        $result = @(& $Command @filter)
        $result.Count | Should -Be 1
        $result[0].$Field | Should -BeExactly $dateString
        $fixture.Response = ConvertTo-Json -Compress -InputObject @{ ResultData = $fixture.Response }
        $result = @(& $Command @filter)
        $result.Count | Should -Be 1
        $result[0].$Field | Should -BeExactly $dateString
    }

    It 'rejects non-scalar assignment principals before matching scalar roles and assignees' {
        $fixture.Response = '[{"Name":"ArrayRole","Role":["a"],"RoleAssignee":"b"},{"Name":"ArrayAssignee","Role":"A","RoleAssigneeName":["b"]},{"Name":"Scalar","Role":"A","RoleAssigneeName":"B"}]'
        { Get-PurviewManagementRoleAssignment -Role a } | Should -Throw '*assignment principal*'
        { Get-PurviewManagementRoleAssignment -Role a -RoleAssignee b } | Should -Throw '*assignment principal*'
        $fixture.Response = '[{"Name":"ArrayRole","Role":["a"],"RoleAssignee":"b"},{"Name":"Other","Role":"A","RoleAssignee":"Other"},{"Name":"Scalar","Role":"A","RoleAssigneeName":"B"}]'
        @(Get-PurviewManagementRoleAssignment -Role a).Name | Should -Be @('Other', 'Scalar')
        @(Get-PurviewManagementRoleAssignment -Role a -RoleAssignee b).Name | Should -Be @('Scalar')
    }

    It 'rejects conflicting case-hold policy ownership even on filtered-out records' {
        $fixture.Response = '[{"Name":"Pilot","PolicyName":"Clean"},{"Name":"Other","PolicyName":"First","Policy":"Second"}]'
        { Get-PurviewCaseHoldRule -Name Pilot } | Should -Throw '*Conflicting compliance rule policy ownership*'
        { Get-PurviewCaseHoldRule -Raw } | Should -Throw '*Conflicting compliance rule policy ownership*'
    }

    It 'rejects empty, reserved, and case-insensitively duplicated mutations before dispatch' {
        { Set-PurviewTransportJournalingConfig -AdditionalParameters @{} } | Should -Throw '*at least one update*'
        foreach ($key in 'TenantId', 'WhatIf', 'Identity', 'voicemailjournalingenabled', 'ExcludeServiceTypeHeader') {
            { Set-PurviewTransportJournalingConfig -AdditionalParameters @{ $key = $true } } | Should -Throw '*duplicate or reserved*'
        }
        $duplicate = [hashtable]::new([StringComparer]::Ordinal)
        $duplicate['Example'] = 1
        $duplicate['example'] = 2
        { Set-PurviewTransportJournalingConfig -AdditionalParameters $duplicate } | Should -Throw '*duplicate or reserved*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'previews the update with WhatIf without writing or reading back' {
        Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -PassThru -WhatIf
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'sends only supplied mutation fields and strips the inherited service type' {
        $result = Set-PurviewTransportJournalingConfig -TenantId 'selected-tenant' -JournalingReportNdrTo '<>' -VoicemailJournalingEnabled $false -AdditionalParameters @{ Example = 5 } -Confirm:$false
        $result | Should -BeNullOrEmpty
        $fixture.SessionServiceTypes[0] | Should -BeNullOrEmpty
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            $Uri.AbsoluteUri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/selected-tenant/InvokeCommand' -and
            $Method -eq 'Post' -and $Headers['x-tid'] -eq 'selected-tenant' -and
            $Headers.Referer -eq 'https://purview.microsoft.com/datagovernance/journaling' -and
            $Headers['x-clientpage'] -eq 'Journaling' -and $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
            'x-servicetype' -notin $Headers.Keys -and
            $inputCommand.CmdletName -eq 'Set-TransportConfig' -and $inputCommand.Parameters.Count -eq 3 -and
            $inputCommand.Parameters.JournalingReportNdrTo -eq '<>' -and
            $inputCommand.Parameters.VoicemailJournalingEnabled -is [bool] -and -not $inputCommand.Parameters.VoicemailJournalingEnabled -and
            $inputCommand.Parameters.Example -eq 5
        }
    }

    It 'reads back a unique configuration after one transient response' {
        Mock Invoke-WebRequest {
            $fixture.SessionServiceTypes.Add($WebSession.Headers['x-servicetype'])
            $inputCommand = ($Body | ConvertFrom-Json).CmdletInput
            if ($inputCommand.CmdletName -eq 'Get-TransportConfig') {
                $fixture.Reads++
                if ($fixture.Reads -eq 1) {
                    return @{ StatusCode = 503; Content = 'fixture-private' }
                }
                return @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"VoicemailJournalingEnabled":false}]}' }
            }
            return @{ StatusCode = 204; Headers = @{} }
        } -ModuleName PurviewInternals

        $result = Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -TenantId 'selected-tenant' -PassThru -Confirm:$false
        $result.VoicemailJournalingEnabled | Should -BeFalse
        $fixture.SessionServiceTypes.Count | Should -Be 3
        foreach ($serviceType in $fixture.SessionServiceTypes) {
            $serviceType | Should -BeNullOrEmpty
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $inputCommand = ($Body | ConvertFrom-Json -AsHashtable).CmdletInput
            $inputCommand.CmdletName -eq 'Get-TransportConfig' -and $inputCommand.Count -eq 1 -and
            $Uri.AbsoluteUri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/selected-tenant/InvokeCommand' -and
            $Method -eq 'Post' -and $Headers['x-tid'] -eq 'selected-tenant' -and
            $Headers.Referer -eq 'https://purview.microsoft.com/datagovernance/journaling' -and
            $Headers['x-clientpage'] -eq 'Journaling' -and $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
            'x-servicetype' -notin $Headers.Keys
        }
    }

    It 'caps empty readback at three attempts' {
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $true -PassThru -Confirm:$false } |
            Should -Throw '*PassThru could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'redacts ambiguous and failed readbacks without retrying' -ForEach @(
        @{ ReadJson = '{"value":[{"Name":"one","VoicemailJournalingEnabled":true},{"Name":"fixture-private","VoicemailJournalingEnabled":true}]}' }
        @{ ReadJson = '{"error":{"message":"fixture-private"}}' }
        @{ ReadJson = '{"value":[{"VoicemailJournalingEnabled":true},"fixture-private"]}' }
    ) {
        $fixture.Response = $ReadJson
        Mock Invoke-WebRequest { @{ StatusCode = 204; Headers = @{} } } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $true -PassThru -Confirm:$false } |
            Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'rejects nested errors in <Shape> write acknowledgements before readback' -ForEach $nestedSetterTests {
        $fixture.Response = $ErrorJson
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -PassThru -Confirm:$false } |
            Should -Throw 'Purview reported that Set-TransportConfig failed.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'rejects nested errors in <Shape> readbacks with a redacted failure' -ForEach $nestedSetterTests {
        $fixture.Response = $ErrorJson
        Mock Invoke-WebRequest { @{ StatusCode = 204; Headers = @{} } } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -PassThru -Confirm:$false } |
            Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'rejects a <Case> readback without retrying' -ForEach @(
        @{ Case = 'status-only'; ReadJson = '{"ResultStatus":"Success"}' }
        @{ Case = 'unrelated'; ReadJson = '{"foo":"fixture-private"}' }
        @{ Case = 'contradictory boolean'; ReadJson = '{"VoicemailJournalingEnabled":true,"JournalingReportNdrTo":"ndr@example.test"}' }
        @{ Case = 'non-boolean array'; ReadJson = '{"VoicemailJournalingEnabled":["no"],"JournalingReportNdrTo":"ndr@example.test"}' }
        @{ Case = 'non-boolean string'; ReadJson = '{"VoicemailJournalingEnabled":"false","JournalingReportNdrTo":"ndr@example.test"}' }
        @{ Case = 'contradictory address'; ReadJson = '{"VoicemailJournalingEnabled":false,"JournalingReportNdrTo":"other@example.test"}' }
        @{ Case = 'non-string address'; ReadJson = '{"VoicemailJournalingEnabled":false,"JournalingReportNdrTo":["ndr@example.test"]}' }
        @{ Case = 'missing setting'; ReadJson = '{"VoicemailJournalingEnabled":false}' }
        @{ Case = 'conflicting identity'; ReadJson = '{"Identity":"b","VoicemailJournalingEnabled":false,"JournalingReportNdrTo":"ndr@example.test"}' }
    ) {
        $fixture.Response = $ReadJson
        Mock Invoke-WebRequest { @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Identity":"a"}]}' } } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -JournalingReportNdrTo 'ndr@example.test' -PassThru -Confirm:$false } |
            Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'rejects outer <IdentityField> in <Shape> when nested identity <NestedIdentity>' -ForEach $transportEnvelopeTests {
        $fixture.Response = $ReadJson
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $WriteJson }
        } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }

        $emitted = [System.Collections.Generic.List[object]]::new()
        {
            Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -PassThru -Confirm:$false |
                ForEach-Object { $emitted.Add($_) }
        } | Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
        $emitted.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'rejects an identity-only readback for an AdditionalParameters-only update' {
        $fixture.Response = '{"Identity":"alpha"}'
        {
            Set-PurviewTransportJournalingConfig -AdditionalParameters @{ Example = 5 } -PassThru -Confirm:$false
        } | Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'returns matching typed settings and identity from readback' {
        $fixture.Response = '{"Identity":"A","VoicemailJournalingEnabled":false,"JournalingReportNdrTo":"NDR@Example.test"}'
        Mock Invoke-WebRequest { @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"Identity":"a"}' } } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }

        $result = Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $false -JournalingReportNdrTo 'ndr@example.test' -PassThru -Confirm:$false
        $result.Identity | Should -BeExactly 'A'
        $result.VoicemailJournalingEnabled | Should -BeFalse
        $result.JournalingReportNdrTo | Should -BeExactly 'NDR@Example.test'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'detects active-tenant drift during <Phase> with an explicit target tenant' -ForEach @(
        @{ Phase = 'Set-TransportConfig'; Requests = 1 }
        @{ Phase = 'Get-TransportConfig'; Requests = 2 }
    ) {
        Mock Invoke-WebRequest {
            $fixture.Connection.TenantId = 'changed-tenant'
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"VoicemailJournalingEnabled":true}]}' }
        } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq $Phase
        }

        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $true -TenantId 'selected-tenant' -PassThru -Confirm:$false } |
            Should -Throw '*active Purview portal connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times $Requests -Exactly
    }
}
