[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares fixture variables with tests and the HTTP mock.')]
param()

Describe 'Get-PurviewDataExplorerAggregate' {
    BeforeAll {
        $validRow = '{"LatestTimeOfAzureUpdate":null,"Name":null,"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Actions":null,"Count":0,"DeltaCount":0,"EventDate":null,"WorkloadCount":{"fixture-private-workload":0},"WorkloadDeltaCount":{},"Workloads":{},"DeltaWorkloads":{}}'
        $validSnapshot = '{"CloudName":"M365","Timestamp":"2026-12-31T12:34:56.1234567Z"}'
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:aggregateTestState = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Headers['tenantid'] = 'other'
            $script:purviewPortalSession.Headers['client-type'] = 'purview'
            $script:purviewPortalSession.Cookies.SetCookies([uri]'https://purview.microsoft.com', 'XSRF-TOKEN=synthetic; Path=/')
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' }
        }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        $status = 200
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ StatusCode = $status; Content = $json; Headers = @{ 'Content-Type' = 'application/json' } }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:aggregateTestState.Session
            $script:purviewPortalConnection = $script:aggregateTestState.Connection
            Remove-Variable aggregateTestState -Scope Script
        }
    }

    It 'reads exactly one native request for <Kind> and preserves both empty arrays' -ForEach @(
        @{ Kind = 'Sensitivity' }
        @{ Kind = 'SensitiveInformationType' }
        @{ Kind = 'TrainableClassifier' }
        @{ Kind = 'Retention' }
    ) {
        $json = '{"AggregateType":"' + $Kind + '","Records":[],"SnapshotTimeStamps":[]}'
        $session = InModuleScope PurviewInternals { $script:purviewPortalSession }
        $result = @(Get-PurviewDataExplorerAggregate -ClassificationType $Kind)
        $result | Should -HaveCount 1
        $result[0].ClassificationType | Should -BeExactly $Kind
        ConvertTo-Json $result[0] -Compress | Should -BeExactly ('{"ClassificationType":"' + $Kind + '","Records":[],"SnapshotTimestamps":[]}')
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'POST' -and $Uri -ceq 'https://purview.microsoft.com/apiproxy/purviewplatform/api/v1/insight/GetTypeAggregatesV2' -and
                ((ConvertFrom-Json $Body -AsHashtable).Keys -join ',') -ceq 'type' -and
                (ConvertFrom-Json $Body).type -ceq $Kind -and $ContentType -eq 'application/json' -and
                [object]::ReferenceEquals($WebSession, $session) -and
                $Headers['x-tid'] -ceq '11111111-1111-1111-1111-111111111111' -and
                $Headers['x-clientpage'] -ceq 'dataclassificationcontentexplorer@mip' -and
                $Headers.Referer -ceq 'https://purview.microsoft.com/informationprotection/dataclassification/contentexplorer?tid=11111111-1111-1111-1111-111111111111' -and
                $MaximumRedirection -eq 0
        }
    }

    It 'projects a native singleton row and preserves UTC timestamp precision in <Timestamp>' -ForEach @(
        @{ Timestamp = '2026-12-31T12:34:56.1234567Z' }
        @{ Timestamp = '2026-12-31T12:34:56.12Z' }
        @{ Timestamp = '2026-12-31T12:34:56Z' }
    ) {
        $snapshot = $validSnapshot.Replace('2026-12-31T12:34:56.1234567Z', $Timestamp)
        $json = '{"AggregateType":"Sensitivity","Records":[' + $validRow + '],"SnapshotTimeStamps":[' + $snapshot + ']}'
        $result = @(Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity)
        $result | Should -HaveCount 1
        $result[0].Records -is [array] | Should -BeTrue
        $result[0].Records | Should -HaveCount 1
        $result[0].Records[0].PSObject.Properties.Name -join ',' | Should -BeExactly 'ClassificationId,Count'
        $result[0].Records[0].ClassificationId | Should -BeExactly 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        $result[0].Records[0].Count | Should -Be 0
        $result[0].SnapshotTimestamps -is [array] | Should -BeTrue
        $result[0].SnapshotTimestamps | Should -HaveCount 1
        $result[0].SnapshotTimestamps[0].PSObject.Properties.Name -join ',' | Should -BeExactly 'CloudName,Timestamp'
        $result[0].SnapshotTimestamps[0].CloudName | Should -BeExactly 'M365'
        $result[0].SnapshotTimestamps[0].Timestamp -is [string] | Should -BeTrue
        $result[0].SnapshotTimestamps[0].Timestamp | Should -BeExactly $Timestamp
    }

    It 'preserves distinct rows and ignores unprojected metadata and names' {
        $second = $validRow.Replace('"Count":0', '"Count":2147483648').Replace('aaaaaaaa-', 'bbbbbbbb-').Replace('"Name":null', '"Name":"fixture-private-name"')
        $json = '{"AggregateType":"Sensitivity","Records":[' + $validRow + ',' + $second + '],"SnapshotTimeStamps":[]}'
        $result = Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity
        $result.Records | Should -HaveCount 2
        $result.Records[1].Count | Should -Be 2147483648
        $result | ConvertTo-Json -Depth 5 | Should -Not -Match 'fixture-private|Raw|Workload|Delta'
        $result.SnapshotTimestamps | Should -HaveCount 0
    }

    It 'returns only recognized workload counts from the same response' {
        $json = '{"AggregateType":"Sensitivity","Records":[{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Count":96,"WorkloadCount":{"M365;EXO":10,"M365;Copilot":3,"M365;ODB":33,"M365;SPO":16,"M365;Teams":34},"Workloads":{"private":1}}],"SnapshotTimeStamps":[' + $validSnapshot + ']}'
        $result = Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity -IncludeWorkloadCounts
        $result.Records[0].WorkloadCounts.Workload -join ',' | Should -BeExactly 'Exchange,Copilot,OneDrive,SharePoint,Teams'
        $result.Records[0].WorkloadCounts.Count | Should -Be 5
        ($result.Records[0].WorkloadCounts | ForEach-Object { $_.Count }) -join ',' | Should -BeExactly '10,3,33,16,34'
        $result | ConvertTo-Json -Depth 6 | Should -Not -Match 'private|M365;|Raw'
        $result.SnapshotTimestamps[0].Timestamp | Should -BeExactly '2026-12-31T12:34:56.1234567Z'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'preserves empty and singleton maps and exact large integers' {
        $json = '{"AggregateType":"Sensitivity","Records":[{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Count":0,"WorkloadCount":{}},{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":9223372036854775808,"WorkloadCount":{"M365;EXO":9223372036854775808}}],"SnapshotTimeStamps":[]}'
        $result = Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity -IncludeWorkloadCounts
        $result.Records[0].WorkloadCounts -is [array] | Should -BeTrue
        $result.Records[0].WorkloadCounts | Should -HaveCount 0
        $result.Records[1].WorkloadCounts -is [array] | Should -BeTrue
        $result.Records[1].WorkloadCounts | Should -HaveCount 1
        [string]$result.Records[1].WorkloadCounts[0].Count | Should -BeExactly '9223372036854775808'
    }

    It 'rejects a later <Case> without partial results' -ForEach @(
        @{ Case = 'missing map'; Extra = '' }
        @{ Case = 'null map'; Extra = ',"WorkloadCount":null' }
        @{ Case = 'array'; Extra = ',"WorkloadCount":[]' }
        @{ Case = 'unknown key'; Extra = ',"WorkloadCount":{"fixture-private":1}' }
        @{ Case = 'wrong case'; Extra = ',"WorkloadCount":{"M365;exo":1}' }
        @{ Case = 'disguised key'; Extra = ',"WorkloadCount":{"M365;E\u00adXO":1}' }
        @{ Case = 'mismatch'; Extra = ',"WorkloadCount":{"M365;EXO":2}' }
        @{ Case = 'negative'; Extra = ',"WorkloadCount":{"M365;EXO":-1,"M365;SPO":2}' }
        @{ Case = 'Boolean'; Extra = ',"WorkloadCount":{"M365;EXO":true}' }
        @{ Case = 'decimal'; Extra = ',"WorkloadCount":{"M365;EXO":1.0}' }
        @{ Case = 'text'; Extra = ',"WorkloadCount":{"M365;EXO":"1"}' }
    ) {
        $json = '{"AggregateType":"Sensitivity","Records":[{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Count":0,"WorkloadCount":{}},{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":1' + $Extra + '}],"SnapshotTimeStamps":[]}'
        $outputs = [Collections.Generic.List[object]]::new()
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity -IncludeWorkloadCounts | ForEach-Object { $outputs.Add($_) } } |
            Should -Throw -ExpectedMessage 'Unable to read a complete Data Explorer classification aggregate.*'
        $outputs | Should -HaveCount 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects <Case> without emitting an aggregate' -ForEach @(
        @{ Case = 'an array envelope'; Json = '[{"AggregateType":"Sensitivity","Records":[],"SnapshotTimeStamps":[]}]' }
        @{ Case = 'a null envelope'; Json = 'null' }
        @{ Case = 'a partial envelope'; Json = '{"AggregateType":"Sensitivity","Records":[]}' }
        @{ Case = 'a mis-cased member'; Json = '{"AggregateType":"Sensitivity","records":[],"SnapshotTimeStamps":[]}' }
        @{ Case = 'a mismatched type'; Json = '{"AggregateType":"Retention","Records":[],"SnapshotTimeStamps":[]}' }
        @{ Case = 'an ignorable character in the type'; Json = '{"AggregateType":"Sensiti\u00advity","Records":[],"SnapshotTimeStamps":[]}' }
        @{ Case = 'an ignorable character in an envelope name'; Json = '{"AggregateType":"Sensitivity","Rec\u00adords":[],"SnapshotTimeStamps":[]}' }
        @{ Case = 'a null records array'; Json = '{"AggregateType":"Sensitivity","Records":null,"SnapshotTimeStamps":[]}' }
        @{ Case = 'a scalar snapshot'; Json = '{"AggregateType":"Sensitivity","Records":[],"SnapshotTimeStamps":{}}' }
        @{ Case = 'an unexpected continuation'; Json = '{"AggregateType":"Sensitivity","Records":[],"SnapshotTimeStamps":[],"NextLink":"fixture-private"}' }
        @{ Case = 'a duplicate member'; Json = '{"AggregateType":"Sensitivity","Records":[],"Records":[],"SnapshotTimeStamps":[]}' }
        @{ Case = 'a case-colliding nested member'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":2,"Name":null,"name":"fixture-private"}' }
        @{ Case = 'a late null row'; Row = 'null' }
        @{ Case = 'a late missing count'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}' }
        @{ Case = 'an ignorable character in a record member name'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Cou\u00adnt":1}' }
        @{ Case = 'an invalid ID'; Row = '{"Id":"fixture-private","Count":2}' }
        @{ Case = 'an ID repeated with different casing'; Row = '{"Id":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","Count":2}' }
        @{ Case = 'a string count'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":"2"}' }
        @{ Case = 'a negative count'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":-1}' }
        @{ Case = 'a floating-point count'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":2.0}' }
        @{ Case = 'a Boolean count'; Row = '{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":true}' }
        @{ Case = 'a missing snapshot timestamp'; Snapshot = '{"CloudName":"M365"}' }
        @{ Case = 'an ignorable character in a snapshot member name'; Snapshot = '{"CloudN\u00adame":"M365","Timestamp":"2026-12-31T12:34:56Z"}' }
        @{ Case = 'a non-UTC timestamp'; Snapshot = '{"CloudName":"M365","Timestamp":"2026-12-31T12:34:56+01:00"}' }
        @{ Case = 'an invalid date'; Snapshot = '{"CloudName":"M365","Timestamp":"2026-02-30T12:34:56Z"}' }
        @{ Case = 'a non-string cloud'; Snapshot = '{"CloudName":42,"Timestamp":"2026-12-31T12:34:56Z"}' }
        @{ Case = 'a repeated snapshot'; Snapshot = '{"CloudName":"m365","Timestamp":"2026-12-31T12:34:56.1234567Z"}' }
    ) {
        if ($Row) {
            $json = '{"AggregateType":"Sensitivity","Records":[' + $validRow + ',' + $Row + '],"SnapshotTimeStamps":[]}'
        }
        elseif ($Snapshot) {
            $json = '{"AggregateType":"Sensitivity","Records":[' + $validRow + '],"SnapshotTimeStamps":[' + $validSnapshot + ',' + $Snapshot + ']}'
        }

        $outputs = [Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity | ForEach-Object { $outputs.Add($_) } } | Should -Throw -PassThru
        $outputs | Should -HaveCount 0
        $failure.Exception.Message | Should -BeExactly 'Unable to read a complete Data Explorer classification aggregate. Check the active Purview connection and retry.'
        $failure | Out-String | Should -Not -Match 'fixture-private|aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'redacts a transport exception from the result and error history' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals { throw 'aggregate-fixture-private-transport' }
        $failure = { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity } | Should -Throw -PassThru
        $failure.Exception.Message | Should -BeLike 'Unable to read a complete Data Explorer*'
        $failure.Exception.InnerException | Should -BeNullOrEmpty
        $global:Error.Exception.Message | Should -Not -Contain 'aggregate-fixture-private-transport'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'requires HTTP 200 even for a complete response' {
        $status = 206
        $json = '{"AggregateType":"Sensitivity","Records":[],"SnapshotTimeStamps":[]}'
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity } | Should -Throw '*complete Data Explorer*'
    }

    It 'rejects an invalid type, multiple types and tenant override before dispatch' {
        (Get-Command Get-PurviewDataExplorerAggregate).Parameters.ClassificationType.Attributes.Mandatory | Should -Contain $true
        { Get-PurviewDataExplorerAggregate -ClassificationType sensitivity } | Should -Throw
        { Get-PurviewDataExplorerAggregate -ClassificationType "Sensiti$([char]0xad)vity" } | Should -Throw -ErrorId 'ParameterArgumentValidationError,Get-PurviewDataExplorerAggregate'
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity, Retention } | Should -Throw
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity -TenantId 'other' } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'stops without dispatch when the active tenant is missing' {
        InModuleScope PurviewInternals { $script:purviewPortalConnection = $null }
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity } | Should -Throw '*complete Data Explorer*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'stops without dispatch when the registered route drifts to <RoutePath>' -ForEach @(
        @{ RoutePath = '/purviewplatform/api/v1/insight/GetTypeAggregatesV2?other=true' }
        @{ RoutePath = "/purviewplatform/api/v1/insight/GetTypeAggre$([char]0xad)gatesV2" }
    ) {
        Mock Get-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ stable = $true; surface = 'Proxy'; method = 'POST'; path = $RoutePath }
        }
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity } | Should -Throw '*complete Data Explorer*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'discards the response if the active tenant changes during dispatch' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            $script:purviewPortalConnection.TenantId = '22222222-2222-2222-2222-222222222222'
            [pscustomobject]@{
                StatusCode = 200
                Content = '{"AggregateType":"Sensitivity","Records":[],"SnapshotTimeStamps":[]}'
                Headers = @{ 'Content-Type' = 'application/json' }
            }
        }
        { Get-PurviewDataExplorerAggregate -ClassificationType Sensitivity } | Should -Throw '*complete Data Explorer*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }
}
