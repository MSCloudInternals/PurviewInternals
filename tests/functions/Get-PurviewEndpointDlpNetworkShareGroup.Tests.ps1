Describe 'Endpoint DLP network share inventory' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{ page = $Page } }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json -InputObject $fixture
        }
    }

    It 'keeps network share state uniform regardless of the HTTP requirement' {
        $fixture = '{"ResultData":[{"DlpNetworkShareGroupsPsws":["{\"groupName\":\"Pilot\"}"]}]}'
        InModuleScope PurviewInternals {
            (Get-Command Get-PurviewPolicyConfigState).Parameters.Keys | Should -Not -Contain 'ReadNetworkShareInventory'
            foreach ($strict in $false, $true) {
                $state = Get-PurviewPolicyConfigState -RequireHttp200:$strict
                ($state.NetworkShareGroups -is [array]) | Should -BeTrue
                $state.NetworkShareGroups[0].groupName | Should -BeExactly 'Pilot'
                (ConvertTo-PurviewEndpointDlpNetworkShareGroup -State $state).Name | Should -BeExactly 'Pilot'
                ConvertTo-PurviewEndpointDlpNetworkShareGroup -State $state -NetworkShareGroups $null | Should -BeNullOrEmpty
            }
        }
    }

    It 'blocks replacement writes for <Case> share data' -ForEach @(
        @{ Case = 'broken JSON'; Entries = @('{broken') }
        @{ Case = 'blank PSWS'; Entries = @(' ') }
        @{ Case = 'null PSWS'; Entries = @($null) }
        @{ Case = 'partially parsed PSWS'; Entries = @('{"groupName":"Pilot"}', ' ') }
        @{ Case = 'scalar PSWS'; Entries = @('unexpected') }
        @{ Case = 'missing grouped list'; Entries = @(); Grouped = '{}' }
    ) {
        $fixture = ConvertTo-Json -Depth 6 -InputObject @{ ResultData = @(@{
            EndpointDlpGlobalSettingsPsws = @()
            DlpNetworkShareGroupsPsws = $Entries
            DlpNetworkShareGroups = $Grouped ?? '{"groups":[{"groupName":"Pilot"}]}'
        }) }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {}
        InModuleScope PurviewInternals {
            $state = Get-PurviewPolicyConfigState
            ($state.NetworkShareGroups -is [array]) | Should -BeTrue
            $state.HasWritableEndpointDlpSettings | Should -BeFalse
        }
        { Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -Confirm:$false } | Should -Throw '*readable endpoint DLP settings list*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'recognizes the observed empty PolicyConfig inventory' {
        $fixture = '{"ResultCode":"Success","RecordCount":1,"TotalResultCount":-1,"LastPage":true,"ResultData":[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"}]}'
        @(Get-PurviewEndpointDlpNetworkShareGroup).Count | Should -Be 0
        $settings = Get-PurviewDlpSetting
        ($settings.NetworkShareGroupCount -is [int]) | Should -BeTrue
        $settings.NetworkShareGroupCount | Should -Be 0
        ($settings.NetworkShareGroups -is [array]) | Should -BeTrue
        $settings.NetworkShareGroups.Count | Should -Be 0
    }

    It 'reads one snapshot per command and preserves unknown fields and raw output' {
        $fixture = '{"ResultData":[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[],\"future\":true}","Other":42}]}'
        @(Get-PurviewEndpointDlpNetworkShareGroup -TenantId test).Count | Should -Be 0
        $settings = Get-PurviewDlpSetting -TenantId test
        $settings.NetworkShareGroupCount | Should -BeExactly 0
        ($settings.NetworkShareGroups -is [array]) | Should -BeTrue
        $settings.NetworkShareGroups.Count | Should -Be 0
        $settings.RawPolicyConfig.Other | Should -Be 42
        $settings.RawPolicyConfig.DlpNetworkShareGroups | Should -BeExactly '{"groups":[],"future":true}'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Name -eq 'GetDlpSetting' -and $TenantId -eq 'test' -and $Headers.page -eq 'EndpointDlp'
        }
        Get-PurviewDlpSetting -Raw | ConvertTo-Json -Depth 10 -Compress | Should -BeExactly $fixture
    }

    It 'leaves <case> unknown' -ForEach @(
        @{ case = 'missing inventory'; record = '{"DlpPrinterGroupsPsws":[]}' }
        @{ case = 'missing grouped field'; record = '{"DlpNetworkShareGroupsPsws":[]}' }
        @{ case = 'missing PSWS field'; record = '{"DlpNetworkShareGroups":"{\"groups\":[]}"}' }
        @{ case = 'null PSWS'; record = '{"DlpNetworkShareGroupsPsws":null,"DlpNetworkShareGroups":"{\"groups\":[]}"}' }
        @{ case = 'conflicting PSWS'; record = '{"DlpNetworkShareGroupsPsws":["{}"],"DlpNetworkShareGroups":"{\"groups\":[]}"}' }
        @{ case = 'conflicting grouped field'; record = '{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[{}]}"}' }
        @{ case = 'multiple records'; record = '{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"},{}' }
        @{ case = 'wrapped list'; record = '{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"[{\"groups\":[]}]"}' }
        @{ case = 'non-string PSWS item'; record = '{"DlpNetworkShareGroupsPsws":[{}],"DlpNetworkShareGroups":"{\"groups\":[{}]}"}' }
        @{ case = 'malformed PSWS JSON'; record = '{"DlpNetworkShareGroupsPsws":["{broken"],"DlpNetworkShareGroups":"{\"groups\":[{}]}"}' }
        @{ case = 'duplicate lists'; record = '{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[{}],\"groups\":[]}"}' }
    ) {
        $fixture = '{"ResultData":[' + $record + ']}'
        { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw '*network share group inventory*'
        $settings = Get-PurviewDlpSetting
        $settings.PSObject.Properties.Name | Should -Contain 'NetworkShareGroupCount'
        ($null -eq $settings.NetworkShareGroupCount) | Should -BeTrue
        ($null -eq $settings.NetworkShareGroups) | Should -BeTrue
    }

    It 'accepts explicit Success on the response and record' {
        $fixture = '{"ResultCode":"Success","ResultStatus":"Success","ResultData":[{"ResultStatus":"Success","DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"}]}'
        @(Get-PurviewEndpointDlpNetworkShareGroup).Count | Should -Be 0
        (Get-PurviewDlpSetting).NetworkShareGroupCount | Should -Be 0
    }

    It 'rejects <scope> ResultStatus <status> even with a successful ResultCode' -ForEach @(
        foreach ($scope in 'response', 'record') {
            foreach ($status in '"PartialSuccess"', '"PartialContent"', '"Unknown"', '""', 'null', 'true', '200', '["Success"]', '{}') {
                @{ scope = $scope; status = $status }
            }
        }
    ) {
        $responseStatus = $recordStatus = '"Success"'
        if ($scope -eq 'response') { $responseStatus = $status } else { $recordStatus = $status }
        $fixture = '{"ResultCode":"Success","ResultStatus":' + $responseStatus +
            ',"ResultData":[{"ResultStatus":' + $recordStatus + ',"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"}]}'
        { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw '*network share group inventory*'
        $settings = Get-PurviewDlpSetting
        ($null -eq $settings.NetworkShareGroupCount) | Should -BeTrue
        ($null -eq $settings.NetworkShareGroups) | Should -BeTrue
        Get-PurviewDlpSetting -Raw | ConvertTo-Json -Depth 10 -Compress | Should -BeExactly $fixture
    }

    It 'rejects incomplete metadata <metadata> without suppressing other settings' -ForEach @(
        @{ metadata = '"LastPage":false' }
        @{ metadata = '"LastPage":null' }
        @{ metadata = '"LastPage":"true"' }
        @{ metadata = '"HasMorePages":true' }
        @{ metadata = '"HasMorePages":null' }
        @{ metadata = '"NextLink":"more"' }
        @{ metadata = '"@odata.nextLink":"more"' }
        @{ metadata = '"RecordCount":0' }
        @{ metadata = '"RecordCount":-1' }
        @{ metadata = '"TotalResultCount":2' }
        @{ metadata = '"RecordCount":"1"' }
        @{ metadata = '"ResultCode":"Failure"' }
        @{ metadata = '"ResultCode":206' }
        @{ metadata = '"ResultCode":null' }
    ) {
        $fixture = '{' + $metadata + ',"ResultData":[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}","Other":42}]}'
        { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw '*network share group inventory*'
        $settings = Get-PurviewDlpSetting
        ($null -eq $settings.NetworkShareGroupCount) | Should -BeTrue
        ($null -eq $settings.NetworkShareGroups) | Should -BeTrue
        $settings.RawPolicyConfig.Other | Should -Be 42
        Get-PurviewDlpSetting -Raw | ConvertTo-Json -Depth 10 -Compress | Should -BeExactly $fixture
    }

    It 'rejects malformed grouped JSON without changing raw output' {
        $fixture = '{"ResultData":[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{broken"}]}'
        { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw
        Get-PurviewDlpSetting -Raw | ConvertTo-Json -Depth 10 -Compress | Should -BeExactly $fixture
    }

    Context 'populated inventory' {
        BeforeEach {
            $id = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            $path = '\\files.example.test\Finance'
            $group = [ordered]@{
                groupName = 'Finance[*]'
                groupId = $id
                networkPaths = @($path)
                future = @{ nested = @('one', 'two') }
            }
            $other = [ordered]@{
                future = @{ nested = @('one', 'two') }
                networkPaths = @($path)
                groupId = "{$($id.ToUpperInvariant())}"
                groupName = 'Finance[*]'
            }
            function New-TestNetworkShareFixture($Left, $Right) {
                $record = @{
                    DlpNetworkShareGroupsPsws = @(foreach ($row in $Left) { ConvertTo-Json -InputObject $row -Depth 10 -Compress })
                    DlpNetworkShareGroups = ConvertTo-Json -InputObject @{ groups = @($Right) } -Depth 10 -Compress
                }
                ConvertTo-Json -InputObject @{
                    ResultCode = 'Success'
                    LastPage = $true
                    RecordCount = 1
                    TotalResultCount = -1
                    ResultData = @($record)
                } -Depth 10 -Compress
            }
            $fixture = New-TestNetworkShareFixture $group $other
        }

        It 'compares by value across key order and GUID formats and preserves raw fields' {
            $row = Get-PurviewEndpointDlpNetworkShareGroup
            $row.PSObject.Properties.Name | Should -Be @('Name','Id','NetworkPaths','Raw')
            $row.Name | Should -BeExactly $group.groupName
            $row.Id | Should -BeExactly $id
            ($row.NetworkPaths -is [array]) | Should -BeTrue
            $row.NetworkPaths[0] | Should -BeExactly $path
            $row.Raw.future.nested | Should -Be @('one','two')
            $settings = Get-PurviewDlpSetting
            $settings.NetworkShareGroupCount | Should -Be 1
            ($settings.NetworkShareGroups -is [array]) | Should -BeTrue
            $settings.NetworkShareGroups[0].NetworkPaths[0] | Should -BeExactly $path
            $settings.NetworkShareGroups[0].Raw.groupId | Should -BeExactly $id
        }

        It 'matches literal names and equivalent GUIDs together' {
            (Get-PurviewEndpointDlpNetworkShareGroup -Name 'finance[*]' -Id ([guid]$id).ToString('N')).Id | Should -Be $id
            @(Get-PurviewEndpointDlpNetworkShareGroup -Name 'Finance*').Count | Should -Be 0
            @(Get-PurviewEndpointDlpNetworkShareGroup -Id $id -Name 'Other').Count | Should -Be 0
            @(Get-PurviewEndpointDlpNetworkShareGroup -Id '11111111-1111-1111-1111-111111111111').Count | Should -Be 0
        }

        It 'preserves date-like strings and multiple paths' {
            $date = '2026-01-01T00:00:00Z'
            $second = @{groupName=$date;groupId='11111111-1111-1111-1111-111111111111';networkPaths=@($path,'\\files.example.test\Other')}
            $fixture = New-TestNetworkShareFixture @($group,$second) @($other,$second)
            $row = Get-PurviewEndpointDlpNetworkShareGroup -Name $date
            $row.Name | Should -BeOfType ([string])
            $row.Raw.groupName | Should -BeExactly $date
            $row.NetworkPaths.Count | Should -Be 2
            (Get-PurviewDlpSetting).NetworkShareGroupCount | Should -Be 2
        }

        It 'rejects unusable filters before reading' {
            foreach ($bad in '', '  ', $null) {
                { Get-PurviewEndpointDlpNetworkShareGroup -Name $bad } | Should -Throw
                { Get-PurviewEndpointDlpNetworkShareGroup -Id $bad } | Should -Throw
            }
            { Get-PurviewEndpointDlpNetworkShareGroup -Id 'invalid' } | Should -Throw
            { Get-PurviewEndpointDlpNetworkShareGroup -Id ([guid]::Empty) } | Should -Throw
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'rejects duplicate GUIDs across formats before filtering' {
            $other.groupName = 'Other'
            $fixture = New-TestNetworkShareFixture @($group,$other) @($group,$other)
            { Get-PurviewEndpointDlpNetworkShareGroup -Name 'Other' } | Should -Throw
            ($null -eq (Get-PurviewDlpSetting).NetworkShareGroupCount) | Should -BeTrue
        }

        It 'rejects a conflict in <field>' -ForEach @(
            @{field='networkPaths'; change=@('\\files.example.test\Other')}
            @{field='groupName'; change='finance[*]'}
            @{field='groupId'; change='11111111-1111-1111-1111-111111111111'}
            @{field='future'; change=@{nested=@('two','one')}}
        ) {
            $other[$field] = $change
            $fixture = New-TestNetworkShareFixture $group $other
            { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw
            ($null -eq (Get-PurviewDlpSetting).NetworkShareGroupCount) | Should -BeTrue
        }

        It 'rejects malformed <field> even when both representations agree' -ForEach @(
            @{field='networkPaths'; change='scalar'}
            @{field='networkPaths'; change=@(42)}
            @{field='networkPaths'; change=@($null)}
            @{field='groupName'; change=' '}
            @{field='groupId'; change='invalid'}
            @{field='groupId'; change='00000000-0000-0000-0000-000000000000'}
        ) {
            $group[$field] = $change
            $fixture = New-TestNetworkShareFixture $group $group
            { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw
            ($null -eq (Get-PurviewDlpSetting).NetworkShareGroupCount) | Should -BeTrue
        }
    }
}
