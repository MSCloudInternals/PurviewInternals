[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery data and shares setup variables with tests.')]
param()

Describe 'Audit retention and compliance search Admin commands' {
    BeforeDiscovery {
        $audit = @{ Path = '/audit/auditretentionpolicies'; Page = 'auditretentionpolicies@scc' }
        $search = @{ Path = '/ediscovery'; Page = 'ediscovery@scc' }
        $auditFields = @{
            RetentionDuration = 'OneYear'; RecordTypes = @('ExchangeItem', 'SharePoint')
            Operations = @(); UserIds = @('pilot@example.test'); Priority = 0; Description = ''
        }
        $searchFields = @{
            ExchangeLocation = @('pilot@example.test'); SharePointLocation = @('https://contoso.example.test/sites/pilot')
            PublicFolderLocation = @(); ContentMatchQuery = 'subject:pilot'; Description = ''
        }
        $getters = @(
            ($audit + @{ Command = 'Get-PurviewAuditLogRetentionPolicy'; Backend = 'Get-UnifiedAuditLogRetentionPolicy'; Filters = @{} })
            ($search + @{ Command = 'Get-PurviewComplianceSearch'; Backend = 'Get-ComplianceSearch'; Filters = @{ Case = 'CaseName' } })
            ($search + @{ Command = 'Get-PurviewComplianceSearchAction'; Backend = 'Get-ComplianceSearchAction'; Filters = @{ SearchName = 'SearchName'; Action = 'Action' } })
            @{ Command = 'Get-PurviewDlpSensitiveInformationTypeRulePackage'; Backend = 'Get-DlpSensitiveInformationTypeRulePackage'
                Path = '/dataclassification/sensitiveinfotypes'; Page = 'sensitiveinfotypes@mip'; Filters = @{ Publisher = 'Publisher' } }
            ($search + @{ Command = 'Get-PurviewComplianceCase'; Backend = 'Get-ComplianceCase'; Filters = @{ Status = 'Status' } })
        )
        $mutators = @(
            foreach ($verb in 'New', 'Set', 'Remove') {
                $fields = if ($verb -eq 'Remove') { @{} } else { $auditFields }
                $audit + @{ Command = "$verb-PurviewAuditLogRetentionPolicy"; Backend = "$verb-UnifiedAuditLogRetentionPolicy"
                    Verb = $verb; Read = 'Get-UnifiedAuditLogRetentionPolicy'; Fields = $fields }
            }
            foreach ($verb in 'New', 'Set', 'Start', 'Stop', 'Remove') {
                $fields = switch ($verb) {
                    'New' { $searchFields + @{ Case = 'Case pilot' } }
                    'Set' { $searchFields }
                    default { @{} }
                }
                $search + @{ Command = "$verb-PurviewComplianceSearch"; Backend = "$verb-ComplianceSearch"
                    Verb = $verb; Read = 'Get-ComplianceSearch'; Fields = $fields }
            }
        )
        $pipelineCommands = $mutators.Where({ $_.Verb -ne 'New' })
        $passThruCommands = $mutators.Where({ $_.Verb -ne 'Remove' })
        $pipelineReadbacks = $passThruCommands.Where({ $_.Verb -ne 'New' })
        $setters = $mutators.Where({ $_.Verb -eq 'Set' })
        $parameterized = $mutators.Where({ $_.Verb -in 'New', 'Set' })
    }

    BeforeAll {
        . "$PSScriptRoot/../assets/ErrorHistory.ps1"
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:wave6OriginalConnection = @{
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

        if ($Verb) {
            $targetParameter = if ($Verb -eq 'New') { 'Name' } else { 'Identity' }
            $arguments = $Fields.Clone()
            $arguments[$targetParameter] = 'Pilot'
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave6OriginalConnection.Session
            $script:purviewPortalConnection = $script:wave6OriginalConnection.Connection
            $script:purviewPortalHeaders = $script:wave6OriginalConnection.Headers
            $script:purviewDisconnectEpoch = $script:wave6OriginalConnection.Epoch
            $script:purviewConnectionRevision = $script:wave6OriginalConnection.Revision
            Remove-Variable wave6OriginalConnection -Scope Script
        }
    }

    Context 'Search job status' {
        BeforeEach {
            $job = 'abcdef01-1111-2222-3333-444444444444'
            $caseId = '12345678-1234-1234-1234-123456789012'
            $row = @{ Identity = $job; JobRunId = $job; CaseId = $caseId; Status = 'Starting'; Items = 0
                ContentMatchQuery = 'private-search'; ExchangeLocation = @('private-search'); SuccessResults = 'private-search' }
            $wire = @{ value = @($row) }
            $http = @{ Code = 200 }
            Mock Invoke-WebRequest {
                if ($http.ReplaceSession) {
                    InModuleScope PurviewInternals {
                        $script:purviewPortalSession.Dispose()
                        $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    }
                }
                $json = ConvertTo-Json -InputObject $wire -Compress -Depth 8
                if ($http.Duplicate) { $json = $json.Replace('"Items":0', '"Items":3,"Items":0') }
                @{ StatusCode = $http.Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
            } -ModuleName PurviewInternals
        }

        It 'looks up the normalized job ID exactly once and limits status metadata' {
            $row.JobRunId = $job.ToUpperInvariant()
            $report = Get-PurviewComplianceSearch -JobRunId "{$job}" -TenantId override
            $report.PSObject.Properties.Name | Should -Be @('JobRunId','CaseId','Status','Items')
            $report.JobRunId | Should -BeExactly $job
            $report.CaseId | Should -BeExactly $caseId
            $report.Status | Should -BeExactly 'Starting'
            $report.Items | Should -Be 0
            ($report | ConvertTo-Json) | Should -Not -Match 'private-search'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
                $sent.CmdletName -ceq 'Get-ComplianceSearch' -and $sent.Parameters.Count -eq 1 -and
                    $sent.Parameters.Identity -ceq $job -and $Headers['x-tid'] -ceq 'override'
            }
        }

        It 'retains unknown counts and states without inferring completion' {
            $row.Remove('Items')
            $row.Status = 'Failed'
            $report = Get-PurviewComplianceSearch -JobRunId $job
            $report.Status | Should -Be 'Failed'
            ($null -eq $report.Items) | Should -BeTrue
            $row.Status = 'FutureState'
            $row.Items = 4294967296
            (Get-PurviewComplianceSearch -JobRunId $job).Items | Should -Be 4294967296
        }

        It 'rejects unsupported job lookups before dispatch' {
            foreach ($options in @{ Raw = $true }, @{ Identity = 'x' }, @{ ForCase = 'x' }, @{ Case = 'x' }, @{ TenantId = '/invalid' }) {
                { Get-PurviewComplianceSearch -JobRunId $job @options } | Should -Throw
            }
            foreach ($invalid in '', 'other', [guid]::Empty) {
                { Get-PurviewComplianceSearch -JobRunId $invalid } | Should -Throw
            }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'rejects explicitly blank job tenants without falling back to the active connection' {
            foreach ($blank in '', '   ') {
                { Get-PurviewComplianceSearch -JobRunId $job -TenantId $blank } | Should -Throw
            }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'rejects <_> without returning job or private fields' -ForEach @(
            'missing','fallback list','wrong job','wrong identity','zero case','missing case','blank state','array state','diagnostic','oversize',
            'negative','fraction','string','array count','duplicate count','warning','continued','partial','service error','session replacement'
        ) {
            switch ($_) {
                'missing' { $wire.value = @() }
                'fallback list' { $wire.value += @{ Identity = $caseId; JobRunId = $caseId } }
                'wrong job' { $row.JobRunId = $caseId }
                'wrong identity' { $row.Identity = $caseId }
                'zero case' { $row.CaseId = [guid]::Empty }
                'missing case' { $row.Remove('CaseId') }
                'blank state' { $row.Status = ' ' }
                'diagnostic' { $row.Status = 'Failed: private-search@example.test' }
                'oversize' { $row.Status = 'A' * 65 }
                'array state' { $row.Status = @('Starting') }
                'negative' { $row.Items = -1 }
                'fraction' { $row.Items = 1.2 }
                'string' { $row.Items = '0' }
                'array count' { $row.Items = @(0) }
                'duplicate count' { $http.Duplicate = $true }
                'warning' { $wire.'@odata.warnings' = @('private-search') }
                'continued' { $wire.'@odata.nextLink' = 'private-search' }
                'partial' { $http.Code = 206 }
                'session replacement' { $http.ReplaceSession = $true }
                'service error' { $wire.Error = 'private-search' }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewComplianceSearch -JobRunId $job | ForEach-Object { $seen.Add($_) } } |
                Should -Throw 'Unable to verify compliance search job status.'
            $seen.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-search'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        }
    }

    It 'scopes the search request to a Standard case and filters identity locally' {
        $reply = '{"value":[{"Name":"Other","Identity":"a","CaseId":"c"},{"Name":"Pilot","Identity":"b","CaseId":"c","Status":"NotStarted"}]}'
        $found = @(Get-PurviewComplianceSearch -ForCase 'Case A' -Identity pilot -TenantId override)
        $found.Count | Should -Be 1
        $found[0].Identity | Should -BeExactly 'b'
        $found[0].Status | Should -BeExactly 'NotStarted'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq 'Get-ComplianceSearch' -and $sent.Parameters.Count -eq 1 -and
                $sent.Parameters.Case -ceq 'Case A' -and $Headers['x-tid'] -ceq 'override' -and
                $Headers['x-clientpage'] -ceq 'ediscovery@scc'
        }
    }

    It 'keeps Case local and handles empty and singleton server results' {
        @(Get-PurviewComplianceSearch -ForCase Pilot).Count | Should -Be 0
        $reply = '{"value":[{"Name":"2026-01-01T12:00:00Z","Identity":"a","CaseId":"c"}]}'
        (Get-PurviewComplianceSearch -ForCase Pilot).Name | Should -BeExactly '2026-01-01T12:00:00Z'
        (Get-PurviewComplianceSearch -Case c).Identity | Should -Be 'a'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            -not (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput.Contains('Parameters')
        }
    }

    It 'rejects unsupported search scopes before dispatch' {
        { Get-PurviewComplianceSearch -ForCase ' ' } | Should -Throw
        { Get-PurviewComplianceSearch -ForCase Pilot -Raw } | Should -Throw '*-Raw*'
        { Get-PurviewComplianceSearch -ForCase Pilot -Case Other } | Should -Throw '*-Case*'
        { Get-PurviewComplianceSearch -ForCase Pilot -TenantId 'bad/tenant' } | Should -Throw '*tenant*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects incomplete or ambiguous case search results before filtering <_>' -ForEach @(
        '{"value":[],"@adminapi.warnings":["private"]}'
        '{"value":[],"@odata.nextLink":"private"}'
        '{"value":[],"SearchId":"private"}'
        '{"value":[],"@odata.count":1}'
        '{"value":[{"Name":"Pilot","Identity":"a"},{"Status":"NotStarted"}]}'
    ) {
        $reply = $_
        $seen = [Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewComplianceSearch -ForCase Review -Identity Pilot | ForEach-Object { $seen.Add($_) } } |
            Should -Throw -PassThru
        $failure.Exception.Message | Should -Not -Match 'private'
        $seen.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'sends only the group to Get-ComplianceCase and applies the existing filters locally' {
        $reply = '{"value":[{"Name":"Other","Identity":"a","Status":"Active"},{"Name":"Pilot","Identity":"b","Status":"Active"},{"Name":"Pilot","Identity":"c","Status":"Closed"}]}'
        $cases = @(Get-PurviewComplianceCase -ForRoleGroup 'Case Review' -Status active -Identity pilot -TenantId override)
        $cases.Count | Should -Be 1
        $cases[0].Identity | Should -BeExactly 'b'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq 'Get-ComplianceCase' -and $sent.Parameters.Count -eq 1 -and
                $sent.Parameters.RoleGroup -ceq 'Case Review' -and $Headers['x-tid'] -ceq 'override' -and
                $Headers['x-clientpage'] -ceq 'ediscovery@scc' -and $Headers['x-servicetype'] -ceq 'Ucc'
        }
    }

    It 'preserves every matching case name with and without group scoping' {
        $reply = '{"value":[{"Name":"Pilot","Identity":"b"},{"Name":"Pilot","Identity":"c"}]}'
        foreach ($options in @{}, @{ ForRoleGroup = 'Review' }) {
            @(Get-PurviewComplianceCase @options -Identity pilot).Identity | Should -Be @('b', 'c')
        }
    }

    It 'keeps the Raw abbreviation and distinguishes empty group results from a singleton' {
        (Get-PurviewComplianceCase -R).value.Count | Should -Be 0
        @(Get-PurviewComplianceCase -ForRoleGroup Review).Count | Should -Be 0
        $reply = '{"value":[{"Name":"2026-01-01T12:00:00Z","Identity":"a","Status":"Active"}]}'
        (Get-PurviewComplianceCase -ForRoleGroup Review).Name | Should -BeExactly '2026-01-01T12:00:00Z'
    }

    It 'rejects invalid case group combinations before dispatch' {
        { Get-PurviewComplianceCase -ForRoleGroup '   ' } | Should -Throw
        { Get-PurviewComplianceCase -ForRoleGroup Review -Raw } | Should -Throw '*-Raw*'
        { Get-PurviewComplianceCase -ForRoleGroup Review -TenantId 'bad/path' } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0
    }

    It 'rejects <Issue> before returning a filtered case' -ForEach @(
        @{ Issue = 'case identity on envelope'; Json = '{"CaseId":"a","value":[]}' }
        @{ Issue = 'Admin warning'; Json = '{"value":[],"@adminapi.warnings":["private"]}' }
        @{ Issue = 'OData warning'; Json = '{"value":[],"@odata.warnings":["private"]}' }
        @{ Issue = 'continued page'; Json = '{"value":[{"Name":"Pilot","Identity":"a"}],"@odata.nextLink":"private-next"}' }
        @{ Issue = 'count mismatch'; Json = '{"value":[{"Name":"Pilot","Identity":"a"}],"@odata.count":2}' }
        @{ Issue = 'null collection'; Json = '{"value":null}' }
        @{ Issue = 'late malformed row'; Json = '{"value":[{"Name":"Pilot","Identity":"a"},{"Status":"Closed"}]}' }
        @{ Issue = 'HTTP partial content'; Json = '{"value":[{"Name":"Pilot","Identity":"a"}]}' }
    ) {
        $code = if ($Issue -eq 'HTTP partial content') { 206 } else { 200 }
        Mock Invoke-WebRequest {
            @{ StatusCode = $code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $Json }
        } -ModuleName PurviewInternals
        $rows = [Collections.Generic.List[object]]::new()
        {
            Get-PurviewComplianceCase -ForRoleGroup Review -Identity Pilot | ForEach-Object { $rows.Add($_) }
        } | Should -Throw
        $rows.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> sends a Ucc list request with the explicit tenant and returns decoded records' -ForEach $getters {
        $reply = '{"ResultData":[null,{"Name":"Pilot"},null]}'
        @(& $Command -TenantId 'override').Name | Should -Be 'Pilot'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Backend -and -not $sent.Contains('Parameters') -and
                $Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/override/InvokeCommand' -and
                $Headers['x-tid'] -eq 'override' -and $Headers['x-servicetype'] -eq 'Ucc' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq $Page -and
                $Headers['Referer'] -eq "https://purview.microsoft.com$Path"
        }
    }

    It '<Command> validates late envelopes before Select-Object can take the first record' -ForEach $getters {
        $reply = '{"value":[{"Name":"Pilot"},{"value":[],"ResultData":[]}]}'
        $selected = [System.Collections.Generic.List[object]]::new()
        {
            & $Command | Select-Object -First 1 | ForEach-Object { $selected.Add($_) }
        } | Should -Throw 'Ambiguous compliance response. Multiple response envelopes are present.'
        $selected.Count | Should -Be 0
    }

    It '<Command> rejects a late ambiguous envelope before a downstream remover can write' -ForEach $getters {
        $reply = '{"value":[{"Name":"Pilot"},{"value":[],"ResultData":[]}]}'
        {
            & $Command | Remove-PurviewComplianceSearch -Confirm:$false
        } | Should -Throw 'Ambiguous compliance response. Multiple response envelopes are present.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -ceq $Backend
        }
    }

    It '<Command> preserves raw arrays and envelopes and drops null records from normal output' -ForEach $getters {
        foreach ($reply in 'null', '[]', '[null]', '{"value":[null]}') {
            @(& $Command | ForEach-Object { $_ }).Count | Should -Be 0
        }
        foreach ($reply in '[]', '[null]', '[{"Name":"Pilot"}]', '[{"Name":"Pilot"},{"Name":"Other"}]') {
            $raw = & $Command -Raw
            $raw.GetType().IsArray | Should -BeTrue
            ConvertTo-Json -InputObject $raw -Compress | Should -BeExactly $reply
        }
        $reply = '{"ResultData":[{"Name":"Pilot"}]}'
        (& $Command -Raw).ResultData[0].Name | Should -Be 'Pilot'
    }

    It '<Command> leaves bracket-prefixed scalar strings intact during error inspection' -ForEach $getters {
        foreach ($scalar in '[draft]', '[NaN]', '[1,]') {
            $reply = ConvertTo-Json -InputObject @(@{ Name = 'Pilot'; value = $scalar; ResultData = '{pending}' }) -Compress
            $record = & $Command -Identity 'Pilot'
            $record.value | Should -BeExactly $scalar
            $record.ResultData | Should -BeExactly '{pending}'
            (& $Command -Raw)[0].Name | Should -BeExactly 'Pilot'
        }
    }

    It '<Command> leaves error history intact when checking scalar text in normal and Raw modes' -ForEach $getters {
        $reply = '[{"Name":"Pilot","value":"[draft]","ResultData":"{pending}"}]'
        $originalErrors = $global:Error.ToArray()
        try {
            $global:Error.Clear()
            $null = & $Command
            $global:Error.Count | Should -Be 0
            $null = & $Command -Raw
            $global:Error.Count | Should -Be 0

            Write-Error 'First existing error' -ErrorAction SilentlyContinue
            Write-Error 'Second existing error' -ErrorAction SilentlyContinue
            $previousErrors = $global:Error.ToArray()
            $null = & $Command
            $null = & $Command -Raw
            Assert-ErrorHistory -Expected $previousErrors
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
    }

    It '<Command> preserves all 256 error history entries in normal and Raw modes' -ForEach $getters {
        $reply = '[{"Name":"Pilot","value":"[draft]","ResultData":"{pending}"}]'
        $originalErrors = $global:Error.ToArray()
        try {
            $previousErrors = Initialize-FullErrorHistory

            foreach ($raw in $false, $true) {
                $null = & $Command -Raw:$raw
                Assert-ErrorHistory -Expected $previousErrors
                $global:Error[-1].Exception.Message | Should -BeExactly 'entry1'
            }
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
    }

    It '<Command> filters exact strings and applies all supplied filters' -ForEach $getters {
        $exact = @{ Name = 'PILOT'; Id = '02'; Marker = 'match' }
        $numeric = @{ Name = 'PILOT'; Id = 2; Marker = 'numeric' }
        $stringTwo = @{ Name = 'PILOT'; Id = '2'; Marker = 'string-two' }
        $records = @($null, $exact, $numeric, $stringTwo)
        $filterArguments = @{ Identity = '02' }
        foreach ($filter in $Filters.GetEnumerator()) {
            $field = $filter.Value
            $exact[$field] = 'pIlOt'
            $numeric[$field] = 'pilot'
            $stringTwo[$field] = 'pilot'
            $filterArguments[$filter.Key] = 'PILOT'
            $decoy = $exact.Clone()
            $decoy[$field] = 'pilot extra'
            $decoy.Marker = 'partial match'
            $records += $decoy
        }
        $isRulePackage = $Command -eq 'Get-PurviewDlpSensitiveInformationTypeRulePackage'
        $reply = if ($isRulePackage) {
            # Rule package collections must have unique identifiers before local filtering.
            $decoy.Id = '03'
            $decoy.Name = '02'
            $otherPublisherMatch = @{ Name = 'Other'; Id = '04'; Publisher = $exact.Publisher }
            ConvertTo-Json -InputObject @{ ResultData = @{ value = @($null, $exact, $decoy, $otherPublisherMatch) } } -Depth 5 -Compress
        }
        else {
            ConvertTo-Json -InputObject @{ ResultData = @{ value = $records } } -Depth 5 -Compress
        }
        @(& $Command @filterArguments).Marker | Should -Be @('match')
        if ($isRulePackage) {
            $reply = ConvertTo-Json -InputObject @($numeric) -Compress
            @(& $Command -Identity '2').Count | Should -Be 0
            $reply = ConvertTo-Json -InputObject @($stringTwo) -Compress
        }
        @(& $Command -Identity '2').Marker | Should -Be @('string-two')
        @(& $Command -Identity 'pil').Count | Should -Be 0
        foreach ($filter in $Filters.Keys) {
            $recordField = $Filters[$filter]
            $reply = ConvertTo-Json -InputObject @(@{ Name = 'Numeric'; $recordField = 2 }, @{ Name = 'String'; $recordField = '02' }) -Compress
            $argumentsForFilter = @{ $filter = '02' }
            @(& $Command @argumentsForFilter).Name | Should -Be @('String')
        }
    }

    It '<Command> rejects Raw with every supported filter before sending a request' -ForEach $getters {
        foreach ($filter in @('Identity') + @($Filters.Keys)) {
            $filterArguments = @{ $filter = 'Pilot' }
            { & $Command @filterArguments -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        foreach ($filter in @('Case', 'Publisher', 'Status').Where({ $_ -in $Filters.Keys })) {
            $filterArguments = @{ $filter = '' }
            { & $Command @filterArguments -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> sends the correct cmdlet, body and Ucc headers' -ForEach $mutators {
        $expected = $arguments.Clone()
        if ($Verb -eq 'Remove') {
            $expected.Confirm = $false
        }
        if ($Verb -in 'New', 'Set') {
            $arguments.AdditionalParameters = @{ ExtraOption = @{ Enabled = $false } }
            $expected.ExtraOption = @{ Enabled = $false }
        }

        @(& $Command @arguments -TenantId 'override' -Confirm:$false).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName | Should -BeExactly $Backend
            $sent.Parameters.psbase.Count | Should -Be $expected.Count
            foreach ($key in $expected.Keys) {
                $sent.Parameters.Contains($key) | Should -BeTrue
                ConvertTo-Json -InputObject $sent.Parameters[$key] -Compress | Should -BeExactly (
                    ConvertTo-Json -InputObject $expected[$key] -Compress
                )
            }
            $Method -eq 'Post' -and $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/override/InvokeCommand' -and
                $Headers['x-tid'] -eq 'override' -and $Headers['x-servicetype'] -eq 'Ucc' -and
                $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and $Headers['x-clientpage'] -eq $Page -and
                $Headers['Referer'] -eq "https://purview.microsoft.com$Path"
        }
    }

    It '<Command> previews WhatIf without sending a request' -ForEach $mutators {
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        @(& $Command @arguments -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> refuses an empty update' -ForEach $setters {
        { & $Command -Identity Pilot -AdditionalParameters @{} -Confirm:$false } | Should -Throw '*at least one update*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects reserved extra parameters before sending a request' -ForEach $parameterized {
        foreach ($key in 'identity', 'nAME', 'tenantId', 'confirm', 'description', 'passthru') {
            { & $Command @arguments -AdditionalParameters @{ $key = 'shadow' } -Confirm:$false } |
                Should -Throw '*duplicate or reserved parameter name*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts strings, records and envelope records through the pipeline' -ForEach $pipelineCommands {
        @('first', [pscustomobject]@{ Name = 'second' }, @{ ResultData = @(@{ Identity = 'third' }, @{ Guid = 'fourth' }) }) |
            & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
        foreach ($identity in 'first', 'second', 'third', 'fourth') {
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq $identity
            }
        }
    }

    It '<Command> refuses collections and ambiguous or Keys-shadowed envelopes' -ForEach $pipelineCommands {
        $record = @{ Name = 'Pilot' }
        { & $Command @Fields -InputObject @($record) -Confirm:$false } | Should -Throw '*single compliance record*'
        foreach ($inputRecord in @(
            @{ Identity = 'Pilot'; value = @($record) }
            @{ ResultData = @($record); value = @($record) }
            @{ Keys = @('ResultData'); ResultData = @($record); Identity = 'Pilot' }
            @{ Keys = @('Identity'); ResultData = @($record); value = @($record) }
        )) {
            { & $Command @Fields -InputObject $inputRecord -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
            { $inputRecord | & $Command @Fields -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects encoded competing envelopes before dispatch' -ForEach $pipelineCommands {
        foreach ($field in 'ResultData', 'value') {
            foreach ($encoded in '[{"Name":"inner"}]', '{"Name":"inner"}', '[]') {
                $record = @{ Name = 'outer'; $field = $encoded }
                { $record | & $Command @Fields -Confirm:$false } | Should -Throw '*Ambiguous compliance input*'
            }
        }
        $reply = '{"Name":"outer","ResultData":"[{\"Name\":\"inner\"}]"}'
        { Get-PurviewComplianceSearch -Raw | & $Command @Fields -Confirm:$false } |
            Should -Throw '*Ambiguous compliance input*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-ComplianceSearch'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Backend
        }
    }

    It '<Command> accepts encoded collection envelopes and ordinary scalar fields' -ForEach $pipelineCommands {
        @{ ResultData = '[{"Name":"Pilot","value":"[draft]","ResultData":"{pending}"}]' } |
            & $Command @Fields -Confirm:$false
        @{ Name = 'Pilot'; value = '[draft]'; ResultData = '{pending}' } |
            & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq 'Pilot'
        }
    }

    It '<Command> rejects case-varied envelope keys and case collisions before dispatch' -ForEach $pipelineCommands {
        foreach ($json in @(
            '{"ResultData":"[{\"Name\":\"outer\",\"Value\":[{\"Name\":\"inner\"}]}]"}'
            '{"resultData":"[{\"Name\":\"outer\",\"resultData\":[{\"Name\":\"inner\"}]}]"}'
            '{"name":"outer","resultData":[{"Name":"inner"}]}'
            '{"NAME":"outer","Value":"[{\"Name\":\"inner\"}]"}'
            '{"Name":"outer","value":"[draft]","Value":[{"Name":"inner"}]}'
            '{"ResultData":"[{\"Name\":\"outer\",\"value\":\"[draft]\",\"Value\":[{\"Name\":\"inner\"}]}]"}'
        )) {
            $record = ConvertFrom-Json -InputObject $json -AsHashtable
            { $record | & $Command @Fields -Confirm:$false } | Should -Throw '*compliance*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> accepts case-varied unambiguous envelope and identity keys' -ForEach $pipelineCommands {
        $record = ConvertFrom-Json -InputObject '{"resultData":"[{\"nAmE\":\"Pilot\",\"Value\":\"[draft]\"}]"}' -AsHashtable
        $record | & $Command @Fields -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -ceq 'Pilot'
        }
    }

    It '<Command> stops before the next write if the connection tenant or revision changes' -ForEach $pipelineCommands {
        foreach ($change in 'Tenant', 'Revision') {
            {
                & {
                    'first'
                    InModuleScope PurviewInternals -Parameters @{ Change = $change } {
                        if ($Change -eq 'Tenant') {
                            $script:purviewPortalConnection.TenantId = 'changed-tenant'
                        }
                        else {
                            $script:purviewConnectionRevision = [object]::new()
                        }
                    }
                    'second'
                } | & $Command @Fields -Confirm:$false
            } | Should -Throw '*active Purview portal connection changed*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -eq 'second'
        }
    }

    It '<Command> guards the active tenant between pipeline writes with an explicit target tenant' -ForEach $pipelineCommands {
        {
            & {
                'first'
                InModuleScope PurviewInternals { $script:purviewPortalConnection.TenantId = 'changed-tenant' }
                'second'
            } | & $Command @Fields -TenantId 'override' -Confirm:$false
        } | Should -Throw '*active Purview portal connection changed*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Headers['x-tid'] -eq 'override' -and (ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Identity -eq 'first'
        }
    }

    It '<Command> guards the active tenant after dispatch with an explicit target tenant' -ForEach $mutators {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'changed-tenant' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
        } -ModuleName PurviewInternals
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        { & $Command @arguments -TenantId 'override' -Confirm:$false } |
            Should -Throw '*active Purview portal connection changed*request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> guards the active tenant before retrying readback with an explicit target tenant' -ForEach $passThruCommands {
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'changed-tenant' }
        } -ModuleName PurviewInternals

        { & $Command @arguments -TenantId 'override' -PassThru -Confirm:$false } |
            Should -Throw '*active Purview portal connection changed*request was already attempted*'
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter { $Headers['x-tid'] -eq 'override' }
    }

    It '<Command> retries readback up to three times without repeating the mutation' -ForEach $passThruCommands {
        $attempts = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-WebRequest {
            $wireCommand = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName
            $attempts.Add($wireCommand)
            $content = if ($attempts.Count -eq 4) { '[null,{"Name":"PILOT"}]' } else { '{"ResultData":[]}' }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        (& $Command @arguments -PassThru -Confirm:$false).Name | Should -BeExactly 'PILOT'
        $attempts.ToArray() | Should -Be @($Backend, $Read, $Read, $Read)
    }

    It '<Command> fails bounded readback when the requested identity never appears' -ForEach $passThruCommands {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '[{"Name":"Unrelated"}]' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> fails readback on duplicate identities' -ForEach $passThruCommands {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '[{"Name":"Pilot"},{"Name":"PILOT"}]' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> rejects a write response that contradicts the input name' -ForEach $passThruCommands {
        $reply = '{"ResultData":[{"Name":"Other"}]}'
        if ($Verb -ne 'New') {
            $arguments.Remove('Identity')
            $arguments.InputObject = [pscustomobject]@{ Name = 'Pilot' }
        }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects a readback name that contradicts the input even when DisplayName matches' -ForEach $pipelineReadbacks {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Other","DisplayName":"Pilot"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { [pscustomobject]@{ Name = 'Pilot' } | & $Command @Fields -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> rejects a conflicting write name for direct identity, name alias and piped string' -ForEach $pipelineReadbacks {
        $reply = '{"Name":"Other","Guid":"22222222-2222-2222-2222-222222222222"}'
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $reply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { & $Command @Fields -Identity Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { & $Command @Fields -Name Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { 'Pilot' | & $Command @Fields -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read
        }
    }

    It '<Command> rejects a conflicting readback name for direct identity, name alias and piped string' -ForEach $pipelineReadbacks {
        $reply = '{"Guid":"22222222-2222-2222-2222-222222222222"}'
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"Name":"Other","DisplayName":"Pilot","Guid":"22222222-2222-2222-2222-222222222222"}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { & $Command @Fields -Identity Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { & $Command @Fields -Name Pilot -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        { 'Pilot' | & $Command @Fields -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 12
    }

    It '<Command> checks the write and readback names while allowing distinct secondary GUID fields' -ForEach $pipelineReadbacks {
        $guid = '11111111-1111-1111-1111-111111111111'
        $immutableId = '22222222-2222-2222-2222-222222222222'
        $exchangeObjectId = '33333333-3333-3333-3333-333333333333'
        $reply = ConvertTo-Json -InputObject @{ Name = 'Pilot'; Guid = $guid; ImmutableId = $immutableId; ExchangeObjectId = $exchangeObjectId } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        $readbackReply = $reply.Replace('Pilot', 'Other')
        { & $Command @Fields -Identity $guid -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'

        $readbackReply = $reply.Replace('Pilot', 'PILOT')
        $record = [pscustomobject]@{ Name = 'pilot'; Guid = $guid; ImmutableId = $immutableId; ExchangeObjectId = $exchangeObjectId }
        $verified = $record | & $Command @Fields -PassThru -Confirm:$false
        $verified.Name | Should -BeExactly 'PILOT'
        $verified.ImmutableId | Should -Be $immutableId
        $verified.ExchangeObjectId | Should -Be $exchangeObjectId

        $verifiedByGuid = & $Command @Fields -Identity $guid -PassThru -Confirm:$false
        $verifiedByGuid.Name | Should -BeExactly 'PILOT'
        $verifiedByGuid.ExchangeObjectId | Should -Be $exchangeObjectId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 8
    }

    It '<Command> rejects conflicting assigned identifiers' -ForEach $passThruCommands {
        $reply = '{"ResultData":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '[{"Name":"Pilot","Guid":"22222222-2222-2222-2222-222222222222"}]' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }

    It '<Command> reports a redacted failure when the readback service rejects the request' -ForEach $passThruCommands {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"ErrorMessage":"private-service-detail"}]}' }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }

        $caughtError = { & $Command @arguments -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*' -PassThru
        ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It '<Command> redacts errors nested in encoded results' -ForEach ($getters + $mutators) {
        $reply = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"Message\":\"private-service-detail\"}}]}]"}'
        $caughtError = if ($Verb) {
            { & $Command @arguments -Confirm:$false } | Should -Throw "Purview reported that $Backend failed." -PassThru
        }
        else {
            { & $Command -Raw } | Should -Throw "Purview reported that $Backend failed." -PassThru
        }
        ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}

Describe 'Opaque names in dated responses' {
    BeforeEach {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"value":[{"Name":"2026-01-09T01:02:03Z","displayName":"2026-01-09T01:02:03Z","createdDateTime":"2026-01-09T01:02:03Z"}]}' }
        }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
    }

    It 'keeps date-shaped names searchable and retains typed creation dates' {
        InModuleScope PurviewInternals {
            & {
                $old = $script:purviewPortalSession, $script:purviewPortalConnection, $script:purviewPortalHeaders
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $script:purviewPortalSession = $session
                    $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'offline', '/', 'purview.microsoft.com'))
                    $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'offline' }
                    $script:purviewPortalHeaders = @{}
                    $name = '2026-01-09T01:02:03Z'
                    foreach ($noun in 'ComplianceCase', 'ComplianceSearch', 'ComplianceSearchAction') {
                        $plain = Invoke-PurviewAdminApiCommand -CmdletName "Get-$noun" -RefererPath '/ediscovery' -ClientPage 'ediscovery@scc'
                        $plain.value[0].Name | Should -BeOfType [datetime]
                        $raw = & "Get-Purview$noun" -Raw
                        $raw.value[0].Name | Should -BeExactly $name
                        $raw.value[0].createdDateTime | Should -BeOfType [datetime]
                    }
                    $bare = Invoke-PurviewRegisteredRoute -Name GetEDiscoveryCase
                    $bare.value[0].displayName | Should -BeOfType [datetime]
                    foreach ($command in 'Search','Case') {
                        $record = if ($command -eq 'Search') { Get-PurviewComplianceSearch -Identity $name }
                                  else { Get-PurviewEDiscoveryCase -Name $name }
                        $record.displayName | Should -BeExactly $name
                        $record.createdDateTime | Should -BeOfType [datetime]
                    }
                }
                finally {
                    $script:purviewPortalSession, $script:purviewPortalConnection, $script:purviewPortalHeaders = $old
                    $session.Dispose()
                }
            }
        }
    }

    It 'preserves opaque names when decoding a JSON string inside ResultData' {
        InModuleScope PurviewInternals {
            $name = '2026-01-09T01:02:03Z'
            $response = @{ ResultData = '[{"Name":"2026-01-09T01:02:03Z","createdDateTime":"2026-01-09T01:02:03Z"}]' }
            $record = Get-PurviewComplianceAdminRecord -Response $response
            $record.Name | Should -BeExactly $name
            $record.createdDateTime | Should -BeOfType [datetime]
            (Resolve-PurviewCompliancePipelineIdentity -InputObject $response) | Should -BeExactly $name
        }
    }

    It 'projects identical activity identifiers from encoded and native records' {
        Mock Invoke-PurviewPageRequest -ModuleName PurviewInternals {
            $row = '{"RecordIdentity":"2026-01-09T01:02:03Z","Happened":"2026-01-09T01:02:03Z"}'
            [pscustomobject]@{ LastPage = $true; ResultData = @($row, ($row | ConvertFrom-Json -DateKind String)) }
        }
        $rows = @(Search-PurviewActivityExplorer -TenantId offline)
        $rows.Count | Should -Be 2
        foreach ($row in $rows) {
            $row.RecordIdentity | Should -BeExactly '2026-01-09T01:02:03Z'
            $row.Happened | Should -BeOfType [datetime]
        }
    }
}
