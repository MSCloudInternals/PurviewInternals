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

        It 'requires a true AsPage and a limit from 1 through 10 before any request' {
            { Search-PurviewActivityExplorer -MaxPages 1 } | Should -Throw '*AsPage*'
            { Search-PurviewActivityExplorer -AsPage:$false -MaxPages 2 } | Should -Throw '*AsPage*'
            { Search-PurviewActivityExplorer -AsPage -MaxPages 0 } | Should -Throw
            { Search-PurviewActivityExplorer -AsPage -MaxPages 11 } | Should -Throw
            Should -Invoke Get-PurviewPortalRequestHeader -Times 0 -Exactly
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
            }
            if ($Case -like '*change') { $script:requests.Count | Should -Be 1 }
            elseif ($Json) { $script:requests.Count | Should -Be 2 }
        }
    }
}
