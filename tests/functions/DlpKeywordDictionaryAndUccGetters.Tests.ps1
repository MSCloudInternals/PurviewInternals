[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester consumes discovery data and shares setup variables with tests.')]
param()

Describe 'DLP keyword dictionaries and Ucc Admin getters' {
    BeforeDiscovery {
        $dictionary = @{ Path = '/dataclassification/sensitiveinfotypes'; Page = 'sensitiveinfotypes@mip' }
        $retention = @{ Path = '/datalifecyclemanagement/microsoft365/retentionpolicies'; Page = 'datalifecyclemanagementretentionpolicies@mip' }
        $ediscovery = @{ Path = '/ediscovery'; Page = 'ediscovery@scc' }
        $supervision = @{ Path = '/settings/application-settings/cc'; Page = 'settings_appview@scc-runtime' }
        $getters = @(
            ($dictionary + @{ Command = 'Get-PurviewDlpKeywordDictionary'; Backend = 'Get-DlpKeywordDictionary'; Filters = @{} })
            ($retention + @{ Command = 'Get-PurviewAppRetentionRule'; Backend = 'Get-AppRetentionComplianceRule'; Filters = @{ Policy = 'PolicyId' } })
            ($ediscovery + @{ Command = 'Get-PurviewHoldCompliancePolicy'; Backend = 'Get-HoldCompliancePolicy'; Filters = @{} })
            ($supervision + @{ Command = 'Get-PurviewSupervisoryReviewPolicy'; Backend = 'Get-SupervisoryReviewPolicyV2'; Filters = @{} })
            ($supervision + @{ Command = 'Get-PurviewSupervisoryReviewRule'; Backend = 'Get-SupervisoryReviewRule'; Filters = @{ Policy = 'PolicyName' } })
            @{ Command = 'Get-PurviewRetentionTagStorage'; Backend = 'Get-ComplianceTagStorage'; Filters = @{}
                Path = '/datalifecyclemanagement/microsoft365/labels'; Page = 'datalifecyclemanagementlabels@mip' }
        )
        # These two getters now validate entire collections before feeding mutations.
        $strictGetters = @(
            ($ediscovery + @{ Command = 'Get-PurviewEDiscoveryCaseAdmin'; Backend = 'Get-eDiscoveryCaseAdmin'; Filters = @{} })
            @{ Command = 'Get-PurviewManagementRole'; Backend = 'Get-ManagementRole'; Filters = @{ RoleType = 'RoleType' }
                Path = '/settings/purviewpermissions'; Page = 'purviewpermissions@permission' }
        )
        $cases = @(
            foreach ($verb in 'New', 'Set', 'Remove') {
                $fields = switch ($verb) {
                    'New' { @{ Name = 'Pilot'; Description = ''; FileData = [byte[]]@(0, 255, 128) } }
                    'Set' { @{ Description = 'Updated'; FileData = [byte[]]@(0, 255, 128) } }
                    'Remove' { @{} }
                }
                $dictionary + @{
                    Command = "$verb-PurviewDlpKeywordDictionary"; Backend = "$verb-DlpKeywordDictionary"
                    Verb = $verb; Fields = $fields; Pass = $verb -ne 'Remove'
                    Getter = 'Get-PurviewDlpKeywordDictionary'; Read = 'Get-DlpKeywordDictionary'; IdField = 'DictionaryId'
                }
            }
        )
        $targeted = $cases.Where({ $_.Verb -ne 'New' })
        $readbacks = $cases.Where({ $_.Pass })
        $reserved = @(
            foreach ($row in $readbacks) {
                foreach ($name in 'Name', 'Description', 'FileData', 'Terms', 'Identity', 'InputObject', 'Confirm') {
                    $row + @{ Reserved = $name }
                }
            }
        )
    }
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:wave8aOriginalConnection = @{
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
        $canonicalName = 'Pilot'
        $readRecord = @{ Name = $canonicalName; DictionaryId = $guid }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:wave8aOriginalConnection.Session
            $script:purviewPortalConnection = $script:wave8aOriginalConnection.Connection
            $script:purviewPortalHeaders = $script:wave8aOriginalConnection.Headers
            $script:purviewDisconnectEpoch = $script:wave8aOriginalConnection.Epoch
            $script:purviewConnectionRevision = $script:wave8aOriginalConnection.Revision
            Remove-Variable wave8aOriginalConnection -Scope Script
        }
    }

    It '<Command> sends a Ucc list request with the explicit tenant and streams records' -ForEach $getters {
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

    It '<Command> preserves raw arrays and envelopes and drops null records from normal output' -ForEach $getters {
        foreach ($reply in 'null', '[]', '[null]', '{"value":[null]}', '{"ResultData":null}') {
            @(& $Command | ForEach-Object { $_ }).Count | Should -Be 0
        }
        foreach ($reply in '[]', '[null]', '[{"Name":"Pilot"}]', '[{"Name":"Pilot"},{"Name":"Other"}]') {
            $raw = & $Command -Raw
            $raw.GetType().IsArray | Should -BeTrue
            ConvertTo-Json -InputObject $raw -Compress | Should -BeExactly $reply
        }
        $reply = '{"ResultData":[null,42,true,"plain text",{"Name":"Pilot"}]}'
        @(& $Command).Name | Should -Be @('Pilot')
        ConvertTo-Json -InputObject (& $Command -Raw) -Compress -Depth 5 | Should -BeExactly $reply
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
            $global:Error.Count | Should -Be $previousErrors.Count
            for ($index = 0; $index -lt $previousErrors.Count; $index++) {
                [object]::ReferenceEquals($global:Error[$index], $previousErrors[$index]) | Should -BeTrue
            }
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
            $global:Error.Clear()
            foreach ($number in 1..256) {
                Write-Error "entry$number" -ErrorAction SilentlyContinue
            }
            $global:Error.Count | Should -Be 256
            $previousErrors = $global:Error.ToArray()

            foreach ($raw in $false, $true) {
                $null = & $Command -Raw:$raw
                $global:Error.Count | Should -Be 256
                $global:Error[-1].Exception.Message | Should -BeExactly 'entry1'
                for ($index = 0; $index -lt $previousErrors.Count; $index++) {
                    [object]::ReferenceEquals($global:Error[$index], $previousErrors[$index]) | Should -BeTrue
                }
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
        $reply = ConvertTo-Json -InputObject @{ ResultData = @{ value = $records } } -Depth 5 -Compress
        @(& $Command @filterArguments).Marker | Should -Be @('match')
        @(& $Command -Identity '2').Marker | Should -Be @('string-two')
        @(& $Command -Identity 'pil').Count | Should -Be 0
        foreach ($filter in $Filters.Keys) {
            $recordField = $Filters[$filter]
            $reply = ConvertTo-Json -InputObject @(@{ Name = 'Numeric'; $recordField = 2 }, @{ Name = 'String'; $recordField = '2' }) -Compress
            $argumentsForFilter = @{ $filter = '2' }
            @(& $Command @argumentsForFilter).Name | Should -Be @('String')
        }
    }

    It '<Command> rejects placeholders and ambiguous siblings before filtering or returning raw data' -ForEach $strictGetters {
        foreach ($reply in @(
            '{}'
            '{"value":[{},null]}'
            '{"ResultData":""}'
            '{"value":"  "}'
            '{"ResultData":[null,42,true,"plain text",{"Name":"Pilot"}]}'
            '{"value":[{"Name":"Pilot"}],"ResultData":[{"Name":"Other"}]}'
            '{"vAlUE":[{"Name":"Pilot"},{"vALue":[],"reSultData":[]}]}'
            '{"vAlUE":[{"Name":"Pilot"},{"ExchangeObjectId":"other","resultData":[]}]}'
            '[{"Name":"Pilot","value":"[draft]","ResultData":"{pending}"}]'
        )) {
            $streamed = [System.Collections.Generic.List[object]]::new()
            { & $Command -Identity Pilot | ForEach-Object { $streamed.Add($_) } } | Should -Throw
            $streamed.Count | Should -Be 0
            { & $Command -Raw } | Should -Throw
        }
    }

    It '<Command> preserves valid array shapes and applies exact string filters to unique records' -ForEach $strictGetters {
        foreach ($reply in '[]', '[{"Name":"Pilot"}]', '[{"Name":"Pilot"},{"Name":"Other"}]') {
            $raw = & $Command -Raw
            $raw.GetType().IsArray | Should -BeTrue
            ConvertTo-Json -InputObject $raw -Compress | Should -BeExactly $reply
        }
        $reply = '{"ResultData":[{"Name":"Pilot","Id":"02","RoleType":"Reader"},{"Name":"Other","Id":2,"RoleType":"Reader Extra"}]}'
        (& $Command -Identity '02').Name | Should -Be 'Pilot'
        @(& $Command -Identity '2').Count | Should -Be 0
        @(& $Command -Identity 'pil').Count | Should -Be 0
        if ($Filters.ContainsKey('RoleType')) {
            (& $Command -RoleType reader).Name | Should -Be 'Pilot'
            @(& $Command -RoleType reader -Identity Other).Count | Should -Be 0
        }
    }

    It '<Command> rejects Raw with every supported filter before sending a request' -ForEach ($getters + $strictGetters) {
        foreach ($filter in @('Identity') + @($Filters.Keys)) {
            $filterArguments = @{ $filter = 'Pilot' }
            { & $Command @filterArguments -Raw } | Should -Throw '*-Raw cannot be combined*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> redacts nested Admin API errors in both output modes' -ForEach ($getters + $strictGetters) {
        $reply = '{"ResultData":"[{\"value\":[{\"ErrorData\":{\"Message\":\"private-service-detail\"}}]}]"}'
        foreach ($raw in $false, $true) {
            $caughtError = { & $Command -Raw:$raw } | Should -Throw "Purview reported that $Backend failed." -PassThru
            ($caughtError | Out-String) | Should -Not -Match 'private-service-detail'
        }
    }

    It '<Command> rejects multiple envelopes before streaming records' -ForEach $getters {
        $reply = '{"value":[{"Name":"Pilot"}],"ResultData":[{"Name":"Other"}]}'
        { & $Command } | Should -Throw '*Ambiguous compliance response*'
    }

    It '<Command> validates late ambiguous siblings before streaming any records' -ForEach $getters {
        foreach ($reply in @(
            '{"vAlUE":[{"Name":"Pilot"},{"vALue":[],"reSultData":[]}]}'
            '{"vAlUE":[{"Name":"Pilot"},{"ExchangeObjectId":"other","resultData":[]}]}'
        )) {
            $streamed = [System.Collections.Generic.List[object]]::new()
            { & $Command -Identity Pilot | ForEach-Object { $streamed.Add($_) } } |
                Should -Throw '*Ambiguous compliance response*'
            $streamed.Count | Should -Be 0
        }
    }

    It '<Command> skips empty objects and blank envelope placeholders while preserving Raw' -ForEach $getters {
        foreach ($reply in '{}', '{"value":[{},null]}', '{"ResultData":""}', '{"value":"  "}') {
            @(& $Command).Count | Should -Be 0
            ConvertTo-Json -InputObject (& $Command -Raw) -Depth 5 -Compress | Should -BeExactly $reply
        }
        $reply = '{"value":[null,{},42,{"Name":"real","ResultData":" "},{"Description":"metadata"}]}'
        $records = @(& $Command)
        $records.Count | Should -Be 2
        $records[0].Name | Should -BeExactly 'real'
        $records[0].ResultData | Should -BeExactly ' '
        $records[1].Description | Should -BeExactly 'metadata'
    }

    It '<Command> ignores bracketed scalar array entries and preserves full error history' -ForEach $getters {
        $reply = '{"value":[null,"[draft]","[NaN]","[1,]","{pending}",{"Name":"real"}]}'
        $originalErrors = $global:Error.ToArray()
        try {
            $global:Error.Clear()
            foreach ($number in 1..256) {
                Write-Error "entry$number" -ErrorAction SilentlyContinue
            }
            $global:Error.Count | Should -Be 256
            $previousErrors = $global:Error.ToArray()

            $records = @(& $Command)
            $records.Count | Should -Be 1
            $records[0].Name | Should -BeExactly 'real'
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

    It '<Command> sends the correct cmdlet, body and Ucc headers' -ForEach $cases {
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

    It '<Command> sends trimmed terms as newline-separated UTF-8 bytes' -ForEach $readbacks {
        $arguments.Remove('FileData')
        $cafe = "Caf`u{00E9}"
        $tokyo = "`u{6771}`u{4EAC}"
        $arguments.Terms = @(" $cafe ", '', '  ', " $tokyo ", $cafe)
        & $Command @arguments -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $sent = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $sent.CmdletName -ceq $Backend -and -not $sent.Parameters.Contains('Terms') -and
                ($sent.Parameters.FileData -join ',') -ceq '67,97,102,195,169,10,230,157,177,228,186,172,10,67,97,102,195,169'
        }
    }

    It '<Command> rejects simultaneous Terms and FileData' -ForEach $readbacks {
        { & $Command @arguments -Terms 'word' -Confirm:$false } | Should -Throw '*either -FileData or -Terms*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> rejects empty raw bytes and blank terms' -ForEach $readbacks {
        $arguments.Remove('FileData')
        foreach ($terms in @($null, @(), @('', '   ', "`t"))) {
            { & $Command @arguments -Terms $terms -Confirm:$false } | Should -Throw '*at least one nonblank keyword*'
        }
        foreach ($bytes in @($null, [byte[]]@())) {
            { & $Command @arguments -FileData $bytes -Confirm:$false } | Should -Throw '*at least one byte*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It '<Command> reserves AdditionalParameters key <Reserved>' -ForEach $reserved {
        $extras = @{ $Reserved.ToLowerInvariant() = 'disallowed' }
        { & $Command @arguments -AdditionalParameters $extras -Confirm:$false } | Should -Throw '*duplicate or reserved parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects Set without updates' {
        { Set-PurviewDlpKeywordDictionary -Identity Pilot -Confirm:$false } | Should -Throw '*at least one update parameter*'
        { Set-PurviewDlpKeywordDictionary -Identity Pilot -AdditionalParameters @{} -PassThru -Confirm:$false } |
            Should -Throw '*at least one update parameter*'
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

    It '<Command> redacts nested Admin API write errors' -ForEach $cases {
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
        $result.DictionaryId | Should -BeExactly $guid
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

    It 'blocks <Command> when a later dictionary record is ambiguous (<Shape>)' -ForEach @(
        foreach ($row in $targeted) {
            $row + @{ Shape = 'multiple envelopes'; LateRecord = '{"vALue":[],"reSultData":[]}' }
            $row + @{ Shape = 'identifier and envelope'; LateRecord = '{"ExchangeObjectId":"other","resultData":[]}' }
        }
    ) {
        $reply = '{"vAlUE":[{"Name":"Pilot"},' + $LateRecord + ']}'
        { Get-PurviewDlpKeywordDictionary -Identity Pilot | & $Command @Fields -Confirm:$false } |
            Should -Throw '*Ambiguous compliance response*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpKeywordDictionary'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -ne 'Get-DlpKeywordDictionary'
        }
    }

    It '<Command> rejects a contradictory pipeline <Field> in <Stage> (GUID present <WithGuid>)' -ForEach @(
        foreach ($field in 'DictionaryId', 'KeywordDictionaryId', 'CaseId') {
            $command = if ($field -eq 'CaseId') { 'Set-PurviewComplianceCase' } else { 'Set-PurviewDlpKeywordDictionary' }
            $getter = $command -replace '^Set-', 'Get-'
            foreach ($stage in 'write acknowledgement', 'readback') {
                foreach ($withGuid in $false, $true) {
                    @{ Field = $field; Stage = $stage; WithGuid = $withGuid; Command = $command; Getter = $getter }
                }
            }
        }
    ) {
        $record = @{ Name = 'Pilot'; $Field = 'resource-a' }
        if ($WithGuid) { $record.Guid = $guid }
        $reply = ConvertTo-Json -InputObject $record -Compress
        $acknowledgement = $record.Clone()
        if ($Stage -eq 'write acknowledgement') {
            $acknowledgement[$Field] = 'resource-b'
        }
        else {
            $acknowledgement.Remove($Field)
            if (-not $WithGuid) { $record.Identity = 'resource-a' }
        }
        $writeReply = ConvertTo-Json -InputObject $acknowledgement -Compress
        $record[$Field] = 'resource-b'
        $readbackReply = ConvertTo-Json -InputObject $record -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $writeReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Set-*' }
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*' -and $Headers['x-tid'] -eq 'override'
        }

        { & $Getter | & $Command -Description 'Updated' -PassThru -TenantId 'override' -Confirm:$false } |
            Should -Throw '*could not confirm a unique record*'
        $readAttempts = if ($Stage -eq 'readback') { 3 } else { 0 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times ($readAttempts + 2)
    }

    It '<Command> rejects a contradictory write name before readback' -ForEach $readbacks {
        $reply = '{"Name":"Other"}'
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It '<Command> rejects conflicting dictionary identifiers in readback' -ForEach $readbacks {
        $reply = ConvertTo-Json -InputObject @{ Name = 'Pilot'; DictionaryId = $guid } -Compress
        $readbackReply = ConvertTo-Json -InputObject @{ Name = 'Pilot'; DictionaryId = $otherGuid } -Compress
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readbackReply }
        } -ModuleName PurviewInternals -ParameterFilter { (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq $Read }
        { & $Command @arguments -PassThru -Confirm:$false } | Should -Throw '*could not confirm a unique record*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 4
    }
}
