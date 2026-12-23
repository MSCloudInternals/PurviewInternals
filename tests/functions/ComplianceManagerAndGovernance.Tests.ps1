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
            @{ Command = $command; RawJson = '[{"Name":"Pilot"}]'; ExpectedCount = 1 }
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
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $fixture.Response }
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
        @{ ReadJson = '{"value":[{"Name":"one"},{"Name":"fixture-private"}]}' }
        @{ ReadJson = '{"error":{"message":"fixture-private"}}' }
        @{ ReadJson = '{"value":[{"Name":"one"},"fixture-private"]}' }
    ) {
        $fixture.Response = $ReadJson
        Mock Invoke-WebRequest { @{ StatusCode = 204; Headers = @{} } } -ModuleName PurviewInternals -ParameterFilter {
            ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-TransportConfig'
        }
        { Set-PurviewTransportJournalingConfig -VoicemailJournalingEnabled $true -PassThru -Confirm:$false } |
            Should -Throw 'Set-TransportConfig completed, but PassThru could not confirm a unique record.'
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
