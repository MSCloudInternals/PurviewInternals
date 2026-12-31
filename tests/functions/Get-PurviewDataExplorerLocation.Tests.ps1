[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares fixture variables with tests and the HTTP mock.')]
param()

Describe 'Get-PurviewDataExplorerLocation' {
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
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:aggregateTestState.Session
            $script:purviewPortalConnection = $script:aggregateTestState.Connection
            Remove-Variable aggregateTestState -Scope Script
        }
    }

    BeforeEach {
        $params = @{ ClassificationType = 'Sensitivity'; ClassificationId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
        $payload = @{
            Aggregate = '{"AggregateType":"Sensitivity","Records":[{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Count":12,"WorkloadCount":{"M365;SPO":3,"M365;EXO":9}}],"SnapshotTimeStamps":[]}'
            Types = '[{"Type":"Sensitivity","TagRecords":[{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Name":"A & B+#?"}]}]'
            Root = '{"Id":"other","Count":null,"MorePagesAvailable":false,"PagingContext":null,"FileItems":[],"FolderItems":[{"Name":"https://example.sharepoint.com/sites/a","Count":1,"SourceURL":"private-marker"},{"Name":"https://example.sharepoint.com/sites/b","Count":2}],"TagAggregates":[{"Id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","Count":8},{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Count":3}]}'
            Status = 200
        }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            $code = 200
            if ($Uri -like '*GetTypeAggregatesV2*') { $bodyText = $payload.Aggregate }
            elseif ($Uri -like '*GetTypesV2*') {
                $bodyText = $payload.Types
                if ($payload.PartialTypes) { $code = 206 }
            }
            elseif ($Uri -like '*GetTypePathAggregatesItems*') {
                $bodyText = $payload.Root
                $code = $payload.Status
            }
            else { throw 'Unexpected request.' }
            if ($payload.Drift -and $Uri -like "*$($payload.Drift)*") {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            }
            [pscustomobject]@{ StatusCode = $code; Content = $bodyText; Headers = @{ 'Content-Type' = 'application/json' } }
        }
    }

    It 'reads one root for <Kind> with escaped native name and only projects site counts' -ForEach @(
        @{ Kind = 'Sensitivity' }
        @{ Kind = 'SensitiveInformationType' }
        @{ Kind = 'TrainableClassifier' }
    ) {
        $params.ClassificationType = $Kind
        $payload.Aggregate = $payload.Aggregate.Replace('Sensitivity', $Kind)
        $payload.Types = $payload.Types.Replace('Sensitivity', $Kind)
        $result = Get-PurviewDataExplorerLocation @params
        $result.Count | Should -Be 3
        $result.PSObject.Properties.Name | Should -Not -Contain AggregateSnapshots
        $result.Workload | Should -BeExactly SharePoint
        $result.ClassificationType | Should -BeExactly $Kind
        $result.ClassificationId | Should -BeExactly $params.ClassificationId
        ConvertTo-Json $result.Locations -Compress | Should -BeExactly '[{"Location":"https://example.sharepoint.com/sites/a","Count":1},{"Location":"https://example.sharepoint.com/sites/b","Count":2}]'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'GET' -and ([uri]$Uri).PathAndQuery -ceq "/apiproxy/purviewplatform/api/v1/insight/GetTypePathAggregatesItems?type=$Kind&id=aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa&name=A%20%26%20B%2B%23%3F&source=SPO&group=M365&pagingContext=&searchString=&filter="
        }
    }

    It 'retains <Kind> aggregate snapshots on request without an extra read' -ForEach @(
        @{ Kind = 'empty'; Values = '[]'; Size = 0 }
        @{ Kind = 'singleton'; Values = '[{"CloudName":"M365","Timestamp":"2026-12-31T09:12:00.1234567Z"}]'; Size = 1 }
        @{ Kind = 'multiple'; Values = '[{"CloudName":"M365","Timestamp":"2026-12-31T09:12:00.1234567Z"},{"CloudName":"Other","Timestamp":"2026-12-30T12:00:00Z"}]'; Size = 2 }
    ) {
        $payload.Aggregate = $payload.Aggregate.Replace('"SnapshotTimeStamps":[]', '"SnapshotTimeStamps":' + $Values)
        $result = Get-PurviewDataExplorerLocation @params -IncludeAggregateSnapshots
        $result.AggregateSnapshots.GetType().IsArray | Should -BeTrue
        $result.AggregateSnapshots | Should -HaveCount $Size
        if ($Size) {
            $result.AggregateSnapshots[0].CloudName | Should -BeExactly 'M365'
            $result.AggregateSnapshots[0].Timestamp | Should -BeExactly '2026-12-31T09:12:00.1234567Z'
        }
        if ($Size -eq 2) {
            $result.AggregateSnapshots[1].CloudName | Should -BeExactly 'Other'
            $result.AggregateSnapshots[1].Timestamp | Should -BeExactly '2026-12-30T12:00:00Z'
        }
        ($result | ConvertTo-Json -Depth 5) | Should -Not -Match 'private-marker'
        $result.Count | Should -Be 3
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'rejects a private extra snapshot field without disclosing a partial result' {
        $payload.Aggregate = $payload.Aggregate.Replace('"SnapshotTimeStamps":[]', '"SnapshotTimeStamps":[{"CloudName":"M365","Timestamp":"2026-12-31T09:12:00Z","Detail":"private-snapshot"}]')
        $rows = [Collections.Generic.List[object]]::new()
        { Get-PurviewDataExplorerLocation @params -IncludeAggregateSnapshots | ForEach-Object { $rows.Add($_) } } |
            Should -Throw 'Unable to verify Data Explorer SharePoint locations.*'
        $rows.Count | Should -Be 0
        ($global:Error | Out-String) | Should -Not -Match 'private-snapshot'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'stops before resolving locations for an invalid aggregate timestamp' {
        $payload.Aggregate = $payload.Aggregate.Replace('"SnapshotTimeStamps":[]', '"SnapshotTimeStamps":[{"CloudName":"M365","Timestamp":"bad"}]')
        { Get-PurviewDataExplorerLocation @params -IncludeAggregateSnapshots } | Should -Throw 'Unable to verify Data Explorer SharePoint locations.*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'keeps a singleton location as an array' {
        $payload.Root = $payload.Root.Replace(',{"Name":"https://example.sharepoint.com/sites/b","Count":2}', '').Replace('"Count":1', '"Count":3')
        $result = Get-PurviewDataExplorerLocation @params
        $result.Locations.GetType().IsArray | Should -BeTrue
        $result.Locations | Should -HaveCount 1
    }

    It 'rejects <Reason> atomically' -ForEach @(
        @{ Reason = 'continued'; Old = 'false'; New = 'true' }
        @{ Reason = 'missing cursor'; Old = '"PagingContext":null,'; New = '' }
        @{ Reason = 'cursor'; Old = '"PagingContext":null'; New = '"PagingContext":"private-marker"' }
        @{ Reason = 'files'; Old = '"FileItems":[]'; New = '"FileItems":[{}]' }
        @{ Reason = 'duplicate member'; Old = '"FileItems":[]'; New = '"FileItems":[{}],"FileItems":[]' }
        @{ Reason = 'missing tag'; Old = 'aaaaaaaa'; New = 'cccccccc' }
        @{ Reason = 'duplicate tag'; Old = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'; New = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
        @{ Reason = 'tag mismatch'; Old = '"Count":3'; New = '"Count":2' }
        @{ Reason = 'fractional count'; Old = '"Count":2'; New = '"Count":2.0' }
        @{ Reason = 'total mismatch'; Old = '"Count":2'; New = '"Count":4' }
        @{ Reason = 'duplicate location'; Old = '/sites/b'; New = '/sites/A/' }
        @{ Reason = 'userinfo'; Old = 'https://example'; New = 'https://private-marker@example' }
        @{ Reason = 'query'; Old = '/sites/b'; New = '/sites/b?private-marker' }
        @{ Reason = 'insecure'; Old = 'https:'; New = 'http:' }
        @{ Reason = 'disguised key'; Old = 'FolderItems'; New = 'Folder\u00adItems' }
        @{ Reason = 'partial HTTP'; Old = 'other'; New = 'private-marker' }
    ) {
        $payload.Root = $payload.Root.Replace($Old, $New)
        if ($Reason -eq 'partial HTTP') { $payload.Status = 206 }
        $rows = [Collections.Generic.List[object]]::new()
        { Get-PurviewDataExplorerLocation @params -ErrorAction Ignore | ForEach-Object { $rows.Add($_) } } |
            Should -Throw 'Unable to verify Data Explorer SharePoint locations.*'
        $rows.Count | Should -Be 0
        ($global:Error | Out-String) | Should -Not -Match 'private-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'stops before the root read on an ambiguous definition' {
        $payload.Types = $payload.Types.Replace('}]}' , '},{"Id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Name":"other"}]}')
        { Get-PurviewDataExplorerLocation @params } | Should -Throw 'Unable to verify*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'stops on an absent SharePoint workload' {
        $payload.Aggregate = $payload.Aggregate.Replace('M365;SPO', 'M365;ODB')
        { Get-PurviewDataExplorerLocation @params } | Should -Throw 'Unable to verify*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects unsupported inputs before dispatch' {
        { Get-PurviewDataExplorerLocation -ClassificationType Retention -ClassificationId $params.ClassificationId } | Should -Throw
        { Get-PurviewDataExplorerLocation -ClassificationType Sensitivity -ClassificationId ([guid]::Empty) } | Should -Throw
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'stops on replacement during <Route> without a revision change' -ForEach @(
        @{ Route = 'GetTypeAggregatesV2'; Calls = 1 }
        @{ Route = 'GetTypesV2'; Calls = 2 }
        @{ Route = 'GetTypePathAggregatesItems'; Calls = 3 }
    ) {
        $payload.Drift = $Route
        { Get-PurviewDataExplorerLocation @params } | Should -Throw 'Unable to verify*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $Calls
    }

    It 'rejects <Reason> before requesting locations' -ForEach @(
        @{ Reason = 'partial definitions' }
        @{ Reason = 'duplicate tag name' }
    ) {
        if ($Reason -eq 'partial definitions') { $payload.PartialTypes = $true }
        else { $payload.Types = $payload.Types.Replace('"Name":', '"Name":"private-marker","Name":') }
        $rows = [Collections.Generic.List[object]]::new()
        { Get-PurviewDataExplorerLocation @params | ForEach-Object { $rows.Add($_) } } | Should -Throw 'Unable to verify*'
        $rows.Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }
}
