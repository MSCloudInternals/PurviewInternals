Describe 'Bounded Activity Explorer' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $script:originalConnection = $script:purviewPortalConnection
            $script:originalRevision = $script:purviewConnectionRevision
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic' }
            $script:purviewConnectionRevision = [object]::new()
            $script:requests = [System.Collections.Generic.List[object]]::new()
            $script:pages = [System.Collections.Generic.Queue[object]]::new()
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest {
                $script:requests.Add(@{ Path = $Path; Body = ConvertFrom-Json $Body })
                $script:pages.Dequeue()
            }
        }

        AfterEach {
            $script:purviewPortalConnection = $script:originalConnection
            $script:purviewConnectionRevision = $script:originalRevision
            Remove-Variable requests, pages, originalConnection, originalRevision -Scope Script
        }

        It 'counts returned rows across pages without exposing records, identities or the cursor' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"secret-cursor","ResultData":[{"RecordIdentity":"secret-id","Workload":"Teams","User":"secret-user"},{"RecordIdentity":"b","Workload":"Exchange"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[{"RecordIdentity":"secret-id","Workload":"teams"},{},{"Workload":"   "}]}'))
            $end = [datetime]::UtcNow
            $summary = Search-PurviewActivityExplorer -WorkloadSummary -MaxPages 2 -EndTime $end
            $summary.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.ActivityWorkloadSummary'
            $summary.StartTime | Should -Be $end.AddDays(-1)
            $summary.EndTime | Should -Be $end
            $summary.PagesRead | Should -Be 2
            $summary.LimitReached | Should -BeFalse
            $summary.RecordCount | Should -Be 5
            $summary.MissingWorkloadCount | Should -Be 2
            $summary.DuplicateRecordCount | Should -Be 1
            $summary.MissingIdentityCount | Should -Be 2
            $summary.Workloads.Workload | Should -BeExactly @('Teams', 'Exchange')
            $summary.Workloads.RecordCount | Should -Be @(2, 1)
            $summary.PSObject.Properties.Name | Should -Not -Contain 'Records'
            $summary.PSObject.Properties.Name | Should -Not -Contain 'NextPageParameters'
            ($summary | ConvertTo-Json -Depth 8) | Should -Not -Match 'secret-|WaterMark|Raw'
            $script:requests[1].Body.WaterMark | Should -BeExactly 'secret-cursor'
            Should -Invoke Invoke-PurviewPageRequest -Times 2 -Exactly -ParameterFilter { $RequireHttp200 }
        }

        It 'groups activity labels across native and encoded rows without returning event data' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"hidden-cursor","ResultData":[{"Activity":"Archive created","ActivityId":"hidden-activity","Workload":"hidden-workload","RecordIdentity":"hidden-id","User":"hidden-user"},{"Activity":"File copied","RecordIdentity":"b"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":["{\"Activity\":\"archive CREATED\",\"RecordIdentity\":\"hidden-id\"}",{"Activity":"   "},{"Activity":null},{"ActivityId":"hidden-activity"}]}'))
            $summary = Search-PurviewActivityExplorer -ActivitySummary -MaxPages 2
            $summary.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.ActivitySummary'
            $summary.PagesRead | Should -Be 2
            $summary.LimitReached | Should -BeFalse
            $summary.RecordCount | Should -Be 6
            $summary.MissingActivityCount | Should -Be 3
            $summary.DuplicateRecordCount | Should -Be 1
            $summary.MissingIdentityCount | Should -Be 3
            $summary.Activities.Activity | Should -BeExactly @('Archive created', 'File copied')
            $summary.Activities.RecordCount | Should -Be @(2, 1)
            ($summary | ConvertTo-Json -Depth 6) | Should -Not -Match 'hidden-|WaterMark|Raw|Records|NextPageParameters'
            $script:requests[1].Body.WaterMark | Should -BeExactly 'hidden-cursor'
            Should -Invoke Invoke-PurviewPageRequest -Times 2 -Exactly -ParameterFilter { $RequireHttp200 -and $ValidateJsonMemberNames }
        }

        It 'reports a page limit on an empty activity page and keeps a singleton group as an array' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"more","ResultData":[]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[{"Activity":"Archive created"}]}'))
            $limited = Search-PurviewActivityExplorer -ActivitySummary
            $limited.LimitReached | Should -BeTrue
            $limited.RecordCount | Should -Be 0
            ($limited.Activities -is [array]) | Should -BeTrue
            $limited.Activities.Count | Should -Be 0
            $last = Search-PurviewActivityExplorer -ActivitySummary -WaterMark 'more'
            $last.LimitReached | Should -BeFalse
            ($last.Activities -is [array]) | Should -BeTrue
            $last.Activities.Count | Should -Be 1
            $last.Activities[0].Activity | Should -BeExactly 'Archive created'
        }

        It 'rejects an unsafe activity label on a later page without emitting a partial summary' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"more","ResultData":[{"Activity":"Archive created"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[{"Activity":"alice@example.test"}]}'))
            $received = [Collections.Generic.List[object]]::new()
            { Search-PurviewActivityExplorer -ActivitySummary -MaxPages 2 | ForEach-Object { $received.Add($_) } } |
                Should -Throw 'Activity Explorer could not read a usable page. No report was returned.'
            $received.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPageRequest -Times 2 -Exactly
        }

        It 'defaults to one page and distinguishes a limited empty batch from a terminal one' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"secret-cursor","ResultData":[]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[]}'))
            $summary = Search-PurviewActivityExplorer -WorkloadSummary
            $summary.RecordCount | Should -Be 0
            ($summary.Workloads -is [array]) | Should -BeTrue
            $summary.Workloads.Count | Should -Be 0
            $summary.LimitReached | Should -BeTrue
            ($summary | ConvertTo-Json) | Should -Not -Match 'secret-cursor'
            (Search-PurviewActivityExplorer -WorkloadSummary).LimitReached | Should -BeFalse
        }

        It 'rejects ambiguous output modes before reading' {
            { Search-PurviewActivityExplorer -ActivitySummary -AsPage } | Should -Throw '*AsPage*'
            { Search-PurviewActivityExplorer -ActivitySummary -WorkloadSummary } | Should -Throw '*WorkloadSummary*'
            { Search-PurviewActivityExplorer -WorkloadSummary -AsPage } | Should -Throw '*AsPage*'
            Should -Invoke Get-PurviewPortalRequestHeader -Times 0 -Exactly
        }

        It 'rejects malformed workloads on later pages without partial output or service details' {
            foreach ($bad in '[]','{}','123','true','"secret-\u001b"','"alice@example.test"','"C:\\secret"','"https://example.test"') {
                $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"secret-cursor","ResultData":[{"Workload":"Exchange"}]}'))
                $script:pages.Enqueue((ConvertFrom-Json ('{"LastPage":true,"ResultData":[{"Workload":' + $bad + '}]}')))
                $outputRows = [Collections.Generic.List[object]]::new()
                { Search-PurviewActivityExplorer -WorkloadSummary -MaxPages 2 | ForEach-Object { $outputRows.Add($_) } } |
                    Should -Throw 'Activity Explorer could not read a usable page. No report was returned.'
                $outputRows.Count | Should -Be 0
            }
        }

        It 'rejects incomplete service results for workload summaries' {
            foreach ($json in @(
                '{"LastPage":true,"ResultData":[],"ResultCode":206}'
                '{"LastPage":true,"ResultData":[{}],"IsTruncated":true}'
                '{"LastPage":true,"ResultData":[{}],"RecordCount":2}'
                '{"LastPage":true,"ResultData":[{}],"RecordCount":"1"}'
                '{"LastPage":true,"ResultData":[],"ResultStatus":"PartialContent"}'
                '{"LastPage":true,"ResultData":[{}],"ResultCode":204}'
            )) {
                $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"private-next","ResultData":[{"Workload":"Teams"}]}'))
                $script:pages.Enqueue((ConvertFrom-Json $json))
                $received = [Collections.Generic.List[object]]::new()
                { Search-PurviewActivityExplorer -WorkloadSummary -MaxPages 2 | ForEach-Object { $received.Add($_) } } |
                    Should -Throw 'Activity Explorer could not read a usable page. No report was returned.'
                $received.Count | Should -Be 0
            }
        }

        It 'accepts numeric success codes and distinguishes unknown counts from an empty page' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"ResultCode":200,"RecordCount":1,"WaterMark":"next","ResultData":[{"Workload":"Endpoint devices"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultCode":204,"RecordCount":-1,"IsTruncated":false,"ResultData":[]}'))
            $summary = Search-PurviewActivityExplorer -WorkloadSummary -MaxPages 2
            $summary.PagesRead | Should -Be 2
            $summary.RecordCount | Should -Be 1
            $summary.Workloads[0].Workload | Should -BeExactly 'Endpoint devices'
        }

        It 'counts encoded records while preserving the original record and page modes' {
            $body = [pscustomobject]@{ LastPage = $true; ResultData = @('{"Workload":"Exchange","User":"secret-user"}') }
            1..3 | ForEach-Object { $script:pages.Enqueue($body) }
            $summary = Search-PurviewActivityExplorer -WorkloadSummary
            $summary.Workloads.Count | Should -Be 1
            $summary.Workloads[0].Workload | Should -BeExactly 'Exchange'
            ($summary | ConvertTo-Json -Depth 5) | Should -Not -Match 'secret-user'
            (Search-PurviewActivityExplorer).User | Should -BeExactly 'secret-user'
            (Search-PurviewActivityExplorer -AsPage).Records[0].User | Should -BeExactly 'secret-user'
            Should -Invoke Invoke-PurviewPageRequest -Times 1 -Exactly -ParameterFilter { $RequireHttp200 }
        }

        It 'requires a true AsPage and a limit from 1 through 10 before any request' {
            { Search-PurviewActivityExplorer -MaxPages 1 } | Should -Throw '*AsPage*'
            { Search-PurviewActivityExplorer -AsPage:$false -MaxPages 2 } | Should -Throw '*AsPage*'
            { Search-PurviewActivityExplorer -AsPage -MaxPages 0 } | Should -Throw
            { Search-PurviewActivityExplorer -AsPage -MaxPages 11 } | Should -Throw
            Should -Invoke Get-PurviewPortalRequestHeader -Times 0 -Exactly
        }

        It 'sends an empty JSON watermark and reads exactly one page in <Mode> mode' -ForEach @(
            @{ Mode = 'normal'; Options = @{} }
            @{ Mode = 'bounded'; Options = @{ MaxPages = 1 } }
        ) {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"next","ResultData":[{"RecordIdentity":"a"},{"RecordIdentity":"a"},{}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[{"RecordIdentity":"a"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[]}'))

            $first = Search-PurviewActivityExplorer -AsPage -PageSize 3 @Options
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 1
            $script:pages.Count | Should -Be 2
            $script:requests[0].Body.WaterMark | Should -BeOfType [string]
            $script:requests[0].Body.WaterMark | Should -BeExactly ''
            $first.HasMorePages | Should -BeTrue
            $next = $first.NextPageParameters
            $next.WaterMark | Should -BeExactly 'next'
            $next.PageSize | Should -Be 3
            $next.AsPage | Should -BeTrue
            $next.ContainsKey('MaxPages') | Should -BeFalse
            if ($Mode -eq 'bounded') {
                $first.PagesRead | Should -Be 1
                $first.LimitReached | Should -BeTrue
                $first.DuplicateRecordCount | Should -Be 1
                $first.MissingIdentityCount | Should -Be 1
            }

            $resumed = Search-PurviewActivityExplorer @next -MaxPages 3
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 2
            $script:pages.Count | Should -Be 1
            $script:requests[1].Path | Should -BeExactly $script:requests[0].Path
            $script:requests[1].Body.WaterMark | Should -BeExactly 'next'
            $resumed.PagesRead | Should -Be 1
            $resumed.HasMorePages | Should -BeFalse
            $resumed.LimitReached | Should -BeFalse
            $resumed.NextPageParameters | Should -BeNullOrEmpty
            $resumed.DuplicateRecordCount | Should -Be 0
            $resumed.MissingIdentityCount | Should -Be 0
        }

        It 'keeps 49 then 9 records in order with <Repeats> repeats' -ForEach @(
            @{ FirstOnSecond = 50; Repeats = 0 }
            @{ FirstOnSecond = 49; Repeats = 1 }
        ) {
            $script:pages.Enqueue([pscustomobject]@{
                LastPage = $false
                WaterMark = 'next'
                ResultData = @(1..49 | ForEach-Object { [pscustomobject]@{ RecordIdentity = "id-$_" } })
            })
            $script:pages.Enqueue([pscustomobject]@{
                LastPage = $true
                WaterMark = 'next'
                ResultData = @((@($FirstOnSecond) + (51..58)) | ForEach-Object { '{"RecordIdentity":"id-' + $_ + '"}' })
            })
            $output = @(Search-PurviewActivityExplorer -AsPage -MaxPages 2 -PageSize 50)
            $output.Count | Should -Be 1
            $report = $output[0]
            $report.PagesRead | Should -Be 2
            $report.Records.Count | Should -Be 58
            $report.Records[49].Raw.RecordIdentity | Should -Be "id-$FirstOnSecond"
            $report.Records[-1].RecordIdentity | Should -Be 'id-58'
            $report.DuplicateRecordCount | Should -Be $Repeats
            $report.MissingIdentityCount | Should -Be 0
            $report.HasMorePages | Should -BeFalse
            $report.LimitReached | Should -BeFalse
            $report.NextPageParameters | Should -BeNullOrEmpty
            $script:requests.Count | Should -Be 2
            $script:requests[1].Path | Should -BeExactly $script:requests[0].Path
            $script:requests[1].Body.PageSize | Should -Be 50
            $script:requests[1].Body.WaterMark | Should -BeExactly 'next'
        }

        It 'returns a resumable one-page limit and counts exact identities only within the batch' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"A","ResultData":[{"RecordIdentity":"a"},{"RecordIdentity":"A"},{"RecordIdentity":"a"},{"RecordIdentity":"a"},{"RecordIdentity":" a"},{},{"RecordIdentity":null},{"RecordIdentity":""},{"RecordIdentity":"   "},{"RecordIdentity":"\t"}]}'))
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[]}'))
            $report = Search-PurviewActivityExplorer -AsPage -MaxPages 1 -WaterMark 'a'
            $report.DuplicateRecordCount | Should -Be 2
            $report.MissingIdentityCount | Should -Be 5
            $report.Records.Count | Should -Be 10
            $report.LimitReached | Should -BeTrue
            $report.HasMorePages | Should -BeTrue
            $next = $report.NextPageParameters
            $next.ContainsKey('MaxPages') | Should -BeFalse
            $next.StartTime.Kind | Should -Be 'Utc'
            $next.EndTime.Kind | Should -Be 'Utc'
            $next.TenantId | Should -Be 'synthetic'
            $page = Search-PurviewActivityExplorer @next
            $page.PSObject.Properties.Name | Should -Be @('Records','HasMorePages','NextPageParameters')
            $script:requests[1].Body.WaterMark | Should -BeExactly 'A'
        }

        It 'keeps single-page identity coercion without MaxPages' {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":true,"ResultData":[{"RecordIdentity":["one"]},{"RecordIdentity":{"key":"two"}}]}'))
            $page = Search-PurviewActivityExplorer -AsPage
            $page.Records.Count | Should -Be 2
            $page.Records[0].RecordIdentity | Should -BeExactly 'one'
            $page.Records[1].Raw.RecordIdentity.key | Should -BeExactly 'two'
        }

        It 'follows empty pages up to the limit' {
            foreach ($i in 1..10) {
                $script:pages.Enqueue([pscustomobject]@{ LastPage = $false; WaterMark = "page$i"; ResultData = @() })
            }
            $report = Search-PurviewActivityExplorer -AsPage -MaxPages 10
            $report.PagesRead | Should -Be 10
            $report.Records | Should -HaveCount 0
            $report.LimitReached | Should -BeTrue
            $report.NextPageParameters.WaterMark | Should -Be 'page10'
        }

        It 'emits nothing on <Case> even at the limit' -ForEach @(
            @{ Case = 'repeated cursor'; Json = '{"LastPage":false,"WaterMark":"private-next","ResultData":[]}' }
            @{ Case = 'cycle to input'; Json = '{"LastPage":false,"WaterMark":"private-input","ResultData":[]}' }
            @{ Case = 'missing cursor'; Json = '{"LastPage":false,"ResultData":[]}' }
            @{ Case = 'oversize'; Json = '{"LastPage":true,"ResultData":[{},{}]}' }
            @{ Case = 'bad envelope'; Json = '{"LastPage":"true","ResultData":[]}' }
            @{ Case = 'bad record'; Json = '{"LastPage":true,"ResultData":["private-bad"]}' }
            @{ Case = 'nested array'; Json = '{"LastPage":true,"ResultData":["[{}]"]}' }
            @{ Case = 'object identity'; Json = '{"LastPage":true,"ResultData":[{"RecordIdentity":{"key":"private-id"}}]}' }
            @{ Case = 'array identity'; Json = '{"LastPage":true,"ResultData":[{"RecordIdentity":["private-id"]}]}' }
            @{ Case = 'encoded object identity'; Json = '{"LastPage":true,"ResultData":["{\"RecordIdentity\":{}}"]}' }
            @{ Case = 'encoded array identity'; Json = '{"LastPage":true,"ResultData":["{\"RecordIdentity\":[]}"]}' }
            @{ Case = 'encoded scalar'; Json = '{"LastPage":true,"ResultData":["123"]}' }
            @{ Case = 'encoded null'; Json = '{"LastPage":true,"ResultData":["null"]}' }
            @{ Case = 'null item'; Json = '{"LastPage":true,"ResultData":[null]}' }
            @{ Case = 'scalar'; Json = '{"LastPage":true,"ResultData":[1]}' }
            @{ Case = 'dispatch failure' }
            @{ Case = 'terminal revision swap' }
            @{ Case = 'revision change' }
            @{ Case = 'tenant change' }
        ) {
            $script:pages.Enqueue((ConvertFrom-Json '{"LastPage":false,"WaterMark":"private-next","ResultData":[{"RecordIdentity":"private-id"}]}'))
            if ($Json) { $script:pages.Enqueue((ConvertFrom-Json $Json)) }
            Mock Invoke-PurviewPageRequest { throw 'private-failure' } -ParameterFilter {
                $Case -eq 'dispatch failure' -and $Body.Contains('private-next')
            }
            Mock Invoke-PurviewPageRequest {
                $script:purviewConnectionRevision = [object]::new()
                [pscustomobject]@{ LastPage = $true; ResultData = @() }
            } -ParameterFilter { $Case -eq 'terminal revision swap' -and $Body.Contains('private-next') }
            Mock Get-PurviewPortalRequestHeader {
                if ($Case -eq 'revision change') { $script:purviewConnectionRevision = [object]::new() }
                else { $script:purviewPortalConnection.TenantId = 'changed' }
                @{}
            } -ParameterFilter { $Case -like '*change' -and $script:requests.Count -eq 1 }

            $emitted = [System.Collections.Generic.List[object]]::new()
            $failure = { Search-PurviewActivityExplorer -AsPage -MaxPages 2 -PageSize 1 -WaterMark 'private-input' |
                ForEach-Object { $emitted.Add($_) } } | Should -Throw -PassThru
            $failure.Exception.Message | Should -Not -Match 'private-'
            $emitted.Count | Should -Be 0
            if ($Case -like '*change' -or $Case -eq 'terminal revision swap') {
                $failure.Exception.Message | Should -Match 'connection changed'
            }
            if ($Case -eq 'dispatch failure') {
                Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 2
                $failure.Exception.Message | Should -BeExactly 'Activity Explorer could not read a usable page. No report was returned.'
                $failure.Exception.InnerException | Should -BeNullOrEmpty
            }
            if ($Case -like '*change') { $script:requests.Count | Should -Be 1 }
            elseif ($Json) { $script:requests.Count | Should -Be 2 }
        }
    }
}
