[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The test runner reads fixture state from its isolated runspace after the command terminates.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'previousSession', Justification = 'Pester passes the saved session from BeforeEach to AfterEach.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'BodyFixture', Justification = 'Pester resolves the response body from the shared HTTP mock.')]
param()

Describe 'Purview audit enabled status' {
    BeforeEach {
        $module = Get-Module PurviewInternals
        $previousSession = & $module { $script:purviewPortalSession }
        & $module { $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new() }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'Audit' }
        Mock Get-PurviewPortalContextHeaders -ModuleName PurviewInternals { @{} }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ Headers = @{ 'Content-Type' = 'application/json' }; Content = $BodyFixture }
        }
    }

    AfterEach {
        & $module {
            param($Session)
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $Session
        } $previousSession
    }

    It 'returns a boolean for <BodyFixture>' -ForEach @(
        @{ BodyFixture = 'false'; Expected = $false }
        @{ BodyFixture = '" FaLsE "'; Expected = $false }
        @{ BodyFixture = 'true'; Expected = $true }
        @{ BodyFixture = '"true"'; Expected = $true }
    ) {
        $status = Get-PurviewAuditStatus -TenantId 'synthetic-tenant'
        $status | Should -BeOfType ([bool])
        $status | Should -Be $Expected
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects malformed status <BodyFixture>' -ForEach @(
        @{ BodyFixture = 'null' }
        @{ BodyFixture = '"synthetic-invalid-status"' }
        @{ BodyFixture = '{"enabled":true}' }
        @{ BodyFixture = '1' }
        @{ BodyFixture = '[true]' }
    ) {
        { Get-PurviewAuditStatus -TenantId 'synthetic-tenant' } |
            Should -Throw -ErrorId 'PurviewAuditStatusResponseInvalid*' -ExpectedMessage 'Purview did not return a usable audit enabled status.'
    }

    It 'stops the overview before search and emits no verdict for malformed status' {
        $BodyFixture = '{"enabled":true}'
        Mock Get-PurviewAdminAuditLogConfig -ModuleName PurviewInternals { [pscustomobject]@{ UnifiedAuditLogIngestionEnabled = $true } }
        Mock Get-PurviewAuditSearchResult -ModuleName PurviewInternals { [pscustomobject]@{ Records = @() } }

        $output = [System.Collections.Generic.List[object]]::new()
        { Get-PurviewAuditOverview -TenantId 'synthetic-tenant' -ErrorAction Ignore | ForEach-Object { $output.Add($_) } } |
            Should -Throw -ErrorId 'PurviewAuditStatusResponseInvalid*'
        $output | Should -BeNullOrEmpty
        Should -Invoke Get-PurviewAuditSearchResult -ModuleName PurviewInternals -Exactly -Times 0
    }
}

Describe 'Purview audit search history paging' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'Audit' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected audit history request.' }
    }

    It 'forwards named page size and the exact positional token in one <Wrapper> request' -ForEach @(
        @{ Wrapper = 'Get-PurviewAuditSearchSummary'; PositionalArguments = @('synthetic-tenant', 'Ab+/%2b==') }
        @{ Wrapper = 'Get-PurviewAuditEventAggregate'; PositionalArguments = @('User', 1, 'synthetic-tenant', 'Ab+/%2b==') }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @([pscustomobject]@{ searchUser = 'synthetic-user' }); pageSize = 1 }
        } -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and
            $PreserveJsonArray -and $OpaqueJsonProperty -ceq 'continuationToken' -and
            $PlaceholderValues.PageSize -eq 1 -and $Headers['x-ms-continuationtoken'] -ceq 'Ab+/%2b=='
        }

        @(& $Wrapper @PositionalArguments -PageSize 1) | Should -HaveCount 1
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'rejects invalid or positional page sizes before a route call' {
        foreach ($wrapper in 'Get-PurviewAuditSearchSummary', 'Get-PurviewAuditEventAggregate') {
            { & $wrapper -PageSize 0 } | Should -Throw -ErrorId 'ParameterArgumentValidationError*'
        }
        { Get-PurviewAuditSearchSummary 'synthetic-tenant' 'token' 1 } | Should -Throw -ErrorId 'PositionalParameterNotFound*'
        { Get-PurviewAuditEventAggregate User 1 'synthetic-tenant' 'token' 1 } | Should -Throw -ErrorId 'PositionalParameterNotFound*'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'round-trips the opaque token on the same route and keeps per-page metadata' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ jobId = 'job-1' })
                continuationToken = 'Ab+/%2b=='
                pageNumber = 0
                pageSize = 150
                totalPages = 2
                totalCount = 2
            }
        } -ParameterFilter { $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and $Headers['x-ms-continuationtoken'] -ceq '' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ jobId = 'job-2' })
                pageNumber = 1
                pageSize = 150
                totalPages = 2
                TotalCount = 2
                currentPageResultCount = 1
                resultIndexOffset = 1
                auditSearchRequestMetadata = [pscustomobject]@{ state = 'synthetic' }
            }
        } -ParameterFilter { $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and $Headers['x-ms-continuationtoken'] -ceq 'Ab+/%2b==' }

        $first = Get-PurviewAuditSearchResult -TenantId 'synthetic-tenant'
        $first.HasMorePages | Should -BeTrue
        $first.ContinuationToken | Should -BeExactly 'Ab+/%2b=='
        $display = $first | Out-String
        $display | Should -Match 'HasMorePages'
        $display | Should -Not -Match ([regex]::Escape($first.ContinuationToken))
        $summary = $first | Get-PurviewAuditSearchSummary
        $summary.ContinuationToken | Should -BeExactly $first.ContinuationToken
        $summaryDisplay = $summary | Out-String
        $summaryDisplay | Should -Match 'HasMorePages'
        $summaryDisplay | Should -Not -Match ([regex]::Escape($first.ContinuationToken))
        $first.CurrentPageResultCount | Should -Be 1
        $first.TotalCount | Should -BeOfType ([int])
        $first.Records | Should -HaveCount 1

        $second = Get-PurviewAuditSearchResult -TenantId 'synthetic-tenant' -ContinuationToken $first.ContinuationToken
        $second.HasMorePages | Should -BeFalse
        $second.ContinuationToken | Should -BeNullOrEmpty
        $second.PageNumber | Should -Be 1
        $second.TotalCount | Should -Be 2
        $second.ResultIndexOffset | Should -Be 1
        $second.Records[0].jobId | Should -Be 'job-2'
        $second.AuditSearchRequestMetadata.state | Should -Be 'synthetic'

        $summary = Get-PurviewAuditSearchSummary -InputObject $second
        [object]::ReferenceEquals($summary.Raw, $second) | Should -BeTrue
        $summary.AuditSearchRequestMetadata.state | Should -BeExactly 'synthetic'
        $summaries = @($first, $second | Get-PurviewAuditSearchSummary)
        $summaries | Should -HaveCount 2
        $summaries[0].PageNumber | Should -Be 0
        $summaries[0].ContinuationToken | Should -BeExactly 'Ab+/%2b=='
        $summaries[1].PageNumber | Should -Be 1
        $summaries[1].ContinuationToken | Should -BeNullOrEmpty
        [object]::ReferenceEquals($summaries[0].Raw, $first) | Should -BeTrue
        [object]::ReferenceEquals($summaries[1].Raw, $second) | Should -BeTrue
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'follows a size-one continuation despite zero service counters to a <Shape> terminal page' -ForEach @(
        @{ Shape = 'populated'; TerminalRecords = @([pscustomobject]@{ jobId = 'job-2' }) }
        @{ Shape = 'empty'; TerminalRecords = @() }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ jobId = 'job-1' })
                continuationToken = 'Ab+/%2b=='
                pageNumber = 0
                totalPages = 0
                totalCount = 0
            }
        } -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $PlaceholderValues.PageSize -eq 1 -and
            $Headers['x-ms-continuationtoken'] -ceq ''
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = $TerminalRecords
                currentPageResultCount = 0
                pageNumber = 0
                totalPages = 0
                totalCount = 0
            }
        } -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $PlaceholderValues.PageSize -eq 1 -and
            $Headers['x-ms-continuationtoken'] -ceq 'Ab+/%2b=='
        }

        $first = Get-PurviewAuditSearchResult -PageSize 1
        $first.Records[0].jobId | Should -BeExactly 'job-1'
        $first.HasMorePages | Should -BeTrue

        $second = Get-PurviewAuditSearchResult -PageSize 1 -ContinuationToken $first.ContinuationToken
        $second.HasMorePages | Should -BeFalse
        $second.ContinuationToken | Should -BeNullOrEmpty
        $second.Records | Should -HaveCount $TerminalRecords.Count
        $second.CurrentPageResultCount | Should -Be 0
        $summary = $second | Get-PurviewAuditSearchSummary
        $summary.RecordCount | Should -Be $TerminalRecords.Count
        $summary.CurrentPageResultCount | Should -Be 0
        $summary.TotalCount | Should -Be 0
        if ($TerminalRecords.Count) {
            $second.Records[0].jobId | Should -BeExactly 'job-2'
        }

        foreach ($page in @($first, $second)) {
            $page.PageNumber | Should -Be 0
            $page.TotalCount | Should -Be 0
            $page.TotalPages | Should -Be 0
            $page.RecordCount | Should -Be $page.Records.Count
        }
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects inconsistent local input and disallows mixing it with a request selector' {
        $invalid = [pscustomobject]@{ RecordCount = 2; Records = @() }
        $emptyPage = [pscustomobject]@{ RecordCount = 0; Records = @() }

        { Get-PurviewAuditSearchSummary -InputObject $invalid } | Should -Throw '*page returned by Get-PurviewAuditSearchResult*'
        { $invalid | Get-PurviewAuditSearchSummary } | Should -Throw '*page returned by Get-PurviewAuditSearchResult*'
        { Get-PurviewAuditSearchSummary -InputObject $emptyPage -TenantId 'synthetic-tenant' } | Should -Throw
        { Get-PurviewAuditSearchSummary -InputObject $emptyPage -PageSize 1 } | Should -Throw

        $summary = $emptyPage | Get-PurviewAuditSearchSummary
        $summary.RecordCount | Should -Be 0
        $summary.UniqueUserCount | Should -Be 0
        Should -Invoke Get-PurviewPageHeader -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter { $Page -eq 'Audit' }
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'terminates on a <Shape> captured row under Ignore without a caller try block' -ForEach @(
        @{ Shape = 'null'; Row = 'null'; FromPipeline = $false }
        @{ Shape = 'scalar'; Row = 'false'; FromPipeline = $true }
        @{ Shape = 'nested list'; Row = '[{}]'; FromPipeline = $true }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest, $Row, $FromPipeline)
                $global:auditSummaryFixtureReads = 0
                $global:auditSummaryFixtureContinued = $false
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    function script:Get-PurviewPageHeader {
                        $global:auditSummaryFixtureReads++
                        throw 'Unexpected audit fixture header preparation.'
                    }
                    function script:Invoke-PurviewRegisteredRoute {
                        $global:auditSummaryFixtureReads++
                        throw 'Unexpected audit fixture request.'
                    }
                }

                $json = '{"RecordCount":1,"Records":[' + $Row + '],"AuditSearchRequestMetadata":"synthetic-captured-page-canary"}'
                $page = ConvertFrom-Json $json
                if ($FromPipeline) {
                    $empty = [pscustomobject]@{ RecordCount = 0; Records = @() }
                    $page, $empty | Get-PurviewAuditSearchSummary -ErrorAction Ignore
                }
                else {
                    Get-PurviewAuditSearchSummary -InputObject $page -ErrorAction Ignore
                }
                $global:auditSummaryFixtureContinued = $true
            }).AddArgument($manifest).AddArgument($Row).AddArgument($FromPipeline)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }

            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('auditSummaryFixtureReads') | Should -Be 0
            $output | Should -BeNullOrEmpty
            $state.GetVariable('auditSummaryFixtureContinued') | Should -BeFalse
            ($failure.FullyQualifiedErrorId -split ',', 2)[0] | Should -BeExactly 'PurviewAuditSearchPageInvalid'
            $failure.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::InvalidArgument)
            $failure.Exception | Should -BeOfType ([ArgumentException])
            $failure.Exception.Message | Should -BeExactly 'Supply a page returned by Get-PurviewAuditSearchResult.'
            $failure.TargetObject | Should -BeNullOrEmpty
            (@($failure; $runner.Streams.Error) | Out-String) | Should -Not -Match 'synthetic-captured-page-canary'
        }
        finally {
            $runner.Dispose()
        }
    }

    It 'summarizes the requested history page using createdTimeUtc and searchUser' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageNumber = 2
                continuationToken = 'next'
                pageResult = @(
                    [pscustomobject]@{ createdTimeUtc = '2026-05-31T12:00:00Z'; searchUser = 'one@example.test' }
                    [pscustomobject]@{ createdTimeUtc = '2026-05-29T10:00:00Z'; searchUser = 'two@example.test' }
                    [pscustomobject]@{ createdTimeUtc = '2026-05-30T11:00:00Z'; searchUser = 'one@example.test' }
                )
            }
        } -ParameterFilter { $Name -eq 'GetAuditLogSearch' -and $Headers['x-ms-continuationtoken'] -ceq 'current' }

        $summary = Get-PurviewAuditSearchSummary -ContinuationToken 'current'
        $summary.PageNumber | Should -Be 2
        $summary.CurrentPageResultCount | Should -Be 3
        $summary.ContinuationToken | Should -Be 'next'
        $summary.HasMorePages | Should -BeTrue
        $summary.EarliestCreationTime | Should -Be ([datetime]'2026-05-29T10:00:00Z')
        $summary.LatestCreationTime | Should -Be ([datetime]'2026-05-31T12:00:00Z')
        $summary.UniqueUserCount | Should -Be 2
        $summary.UniqueOperationCount | Should -Be 0
    }

    It 'groups search history by search user and preserves the legacy user fallbacks' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                totalCount = 100
                pageResult = @(
                    [pscustomobject]@{ searchUser = 'a@example.test'; UserId = 'different-user' }
                    [pscustomobject]@{ searchUser = 'a@example.test' }
                    [pscustomobject]@{ searchUser = 'b@example.test' }
                    [pscustomobject]@{ searchUser = ' '; UserId = 'b@example.test'; Actor = 'different-user' }
                    [pscustomobject]@{ UserKey = 'legacy-key' }
                    [pscustomobject]@{ Actor = 'legacy-actor' }
                    [pscustomobject]@{ jobId = 'no-user' }
                )
            }
        } -ParameterFilter { $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and $Headers['x-ms-continuationtoken'] -ceq '' }

        $groups = @(Get-PurviewAuditEventAggregate -By User -TenantId 'synthetic-tenant')
        $groups | Should -HaveCount 5
        $groups[0].GroupBy | Should -BeExactly 'User'
        $groups[0].Value | Should -BeExactly 'a@example.test'
        $groups[0].Count | Should -Be 2
        $groups[0].Percentage | Should -Be 28.57
        $groups[0].Raw[0].UserId | Should -BeExactly 'different-user'
        $groups[1].Value | Should -BeExactly 'b@example.test'
        $groups[1].Count | Should -Be 2
        $groups.Value | Should -Contain 'legacy-key'
        $groups.Value | Should -Contain 'legacy-actor'
        $unknown = $groups | Where-Object Value -eq '[Unknown]'
        $unknown.Count | Should -Be 1
        $unknown.Raw[0].jobId | Should -BeExactly 'no-user'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'aggregates only the selected continuation page with the original opaque token' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ searchUser = 'first-page@example.test' })
                continuationToken = 'Ab+/%2b=='
            }
        } -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and
            $Headers['x-ms-continuationtoken'] -ceq ''
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                totalCount = 120
                continuationToken = 'later-page'
                pageResult = @(
                    [pscustomobject]@{ searchUser = 'shared@example.test' }
                    [pscustomobject]@{ searchUser = 'shared@example.test' }
                    [pscustomobject]@{ searchUser = 'other@example.test' }
                )
            }
        } -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic-tenant' -and
            $Headers['x-ms-continuationtoken'] -ceq 'Ab+/%2b=='
        }

        $first = Get-PurviewAuditSearchResult -TenantId 'synthetic-tenant'
        $groups = @(Get-PurviewAuditEventAggregate -By User -Top 1 -TenantId 'synthetic-tenant' -ContinuationToken $first.ContinuationToken)

        $groups | Should -HaveCount 1
        $groups[0].Value | Should -BeExactly 'shared@example.test'
        $groups[0].Count | Should -Be 2
        $groups[0].Percentage | Should -Be 66.67
        $groups[0].Raw | Should -HaveCount 2
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'returns typed empty records and zero summary counts for a null page' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = $null; continuationToken = $null; totalCount = 0 }
        }

        $result = Get-PurviewAuditSearchResult
        $result.RecordCount | Should -Be 0
        $result.CurrentPageResultCount | Should -Be 0
        ,$result.Records | Should -BeOfType ([object[]])
        $result.Records | Should -HaveCount 0
        $result.HasMorePages | Should -BeFalse

        $summary = Get-PurviewAuditSearchSummary
        $summary.EarliestCreationTime | Should -BeNullOrEmpty
        $summary.UniqueUserCount | Should -Be 0
    }

    It 'accepts <Shape> on a history page' -ForEach @(
        @{ Shape = 'missing flag'; ResponseJson = '{"pageResult":[],"continuationToken":"next"}'; More = $true }
        @{ Shape = 'native false'; ResponseJson = '{"pageResult":[],"hasMorePages":false}'; More = $false }
        @{ Shape = 'native true'; ResponseJson = '{"pageResult":[],"hasMorePages":true,"continuationToken":"next"}'; More = $true }
        @{ Shape = 'string false'; ResponseJson = '{"pageResult":[],"hasMorePages":"False"}'; More = $false }
        @{ Shape = 'string true'; ResponseJson = '{"pageResult":[],"hasMorePages":"True","continuationToken":"next"}'; More = $true }
    ) {
        $fixtureResponse = ConvertFrom-Json $ResponseJson
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $fixtureResponse }
        (Get-PurviewAuditSearchResult).HasMorePages | Should -Be $More
    }

    It 'rejects <Shape> instead of reporting an empty history page' -ForEach @(
        @{ Shape = 'an absent response'; ResponseJson = 'null' }
        @{ Shape = 'a text response'; ResponseJson = '"fixture-canary"' }
        @{ Shape = 'an object without pageResult'; ResponseJson = '{"message":"fixture-canary"}' }
        @{ Shape = 'an error envelope'; ResponseJson = '{"pageResult":null,"error":{"message":"fixture-canary"}}' }
        @{ Shape = 'a scalar pageResult'; ResponseJson = '{"pageResult":"fixture-canary"}' }
        @{ Shape = 'a scalar row'; ResponseJson = '{"pageResult":["fixture-canary"]}' }
        @{ Shape = 'missing promised continuation'; ResponseJson = '{"pageResult":[],"hasMorePages":true}' }
        @{ Shape = 'string true without continuation'; ResponseJson = '{"pageResult":[],"hasMorePages":"true"}' }
        @{ Shape = 'numeric flag'; ResponseJson = '{"pageResult":[],"hasMorePages":1}' }
        @{ Shape = 'null flag'; ResponseJson = '{"pageResult":[],"hasMorePages":null}' }
        @{ Shape = 'invalid string flag'; ResponseJson = '{"pageResult":[],"hasMorePages":"unknown"}' }
        @{ Shape = 'array flag with continuation'; ResponseJson = '{"pageResult":[],"hasMorePages":[false],"continuationToken":"next"}' }
        @{ Shape = 'blank promised continuation'; ResponseJson = '{"pageResult":[],"hasMorePages":true,"continuationToken":"  "}' }
        @{ Shape = 'a non-string continuation'; ResponseJson = '{"pageResult":[],"continuationToken":{"value":"fixture-canary"}}' }
    ) {
        $fixtureResponse = ConvertFrom-Json $ResponseJson
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $fixtureResponse }

        { Get-PurviewAuditSearchResult -ErrorAction Stop } |
            Should -Throw -ErrorId 'PurviewAuditSearchResponseInvalid*' -ExpectedMessage 'Purview did not return a usable audit history page. Retry the audit history read.'
    }

    It 'leaves the ordinary first page on the shared proxy session' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.MaximumRedirection = 7
            Mock Invoke-PurviewRegisteredRoute {
                Invoke-PurviewProxyRequest -Path '/adtsch/AuditLogSearch?pageSize=150' -Headers $Headers
            }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"pageResult":[]}' }
            }

            (Get-PurviewAuditSearchResult).RecordCount | Should -Be 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $WebSession -eq $script:purviewPortalSession -and $WebSession.MaximumRedirection -eq 7
            }
        }
    }
}

Describe 'Audit continuation wire diagnostics' {
    It 'rejects <case> before returning any history' -ForEach @(
        @{ case = 'partial content'; code = 206; fixtureJson = '{"pageResult":[]}'; expected = 'Purview apiproxy request failed for GET. HTTP 206.' }
        @{ case = 'conflicting job status'; code = 200; fixtureJson = '{"pageResult":[{"status":"Failed","status":"Succeeded"}]}'; expected = 'Purview apiproxy returned an invalid JSON response.' }
        @{ case = 'hidden continuation'; code = 200; fixtureJson = '{"pageResult":[],"continuationToken":"next","continuationToken":null}'; expected = 'Purview apiproxy returned an invalid JSON response.' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ code = $code; fixtureJson = $fixtureJson; expected = $expected } {
            param($code, $fixtureJson, $expected)
            $previousSession = $script:purviewPortalSession
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession = $session
            Mock Get-PurviewPageHeader { @{} }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = $code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $fixtureJson }
            }

            try {
                $pages = [System.Collections.Generic.List[object]]::new()
                { Get-PurviewAuditSearchResult -TenantId 'fixture-tenant' | ForEach-Object { $pages.Add($_) } } |
                    Should -Throw -ExpectedMessage $expected
                $pages.Count | Should -Be 0
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
            }
            finally {
                $script:purviewPortalSession = $previousSession
                $session.Dispose()
            }
        }
    }

    It 'keeps date-looking continuation values opaque without changing record dates' {
        InModuleScope PurviewInternals {
            $previousSession = $script:purviewPortalSession
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession = $session
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'Audit' }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = if ($Headers['x-ms-continuationtoken']) { '{"pageResult":[]}' }
                        else { '{"continuationToken":"2026-01-10T01:02:03.1234567+02:00","pageResult":[{"CreatedTimeUtc":"2026-01-09T01:02:03Z"}]}' }
                }
            }

            try {
                $first = Get-PurviewAuditSearchResult -TenantId 'fixture-tenant'
                $first.ContinuationToken | Should -BeExactly '2026-01-10T01:02:03.1234567+02:00'
                $first.Records[0].CreatedTimeUtc | Should -BeOfType ([datetime])
                $terminal = Get-PurviewAuditSearchResult -TenantId 'fixture-tenant' -ContinuationToken $first.ContinuationToken
                $terminal.HasMorePages | Should -BeFalse
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    $Headers['x-ms-continuationtoken'] -ceq '2026-01-10T01:02:03.1234567+02:00'
                }
            }
            finally {
                $script:purviewPortalSession = $previousSession
                $session.Dispose()
            }
        }
    }

    It 'rejects a singleton outer audit envelope array' {
        InModuleScope PurviewInternals {
            $previousSession = $script:purviewPortalSession
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession = $session
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'Audit' }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '[{"pageResult":[]}]'
                }
            }

            try {
                { Get-PurviewAuditSearchResult -TenantId 'fixture-tenant' } |
                    Should -Throw -ErrorId 'PurviewAuditSearchResponseInvalid'
            }
            finally {
                $script:purviewPortalSession = $previousSession
                $session.Dispose()
            }
        }
    }

    It 'rejects a foreign initial destination before sending any headers' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Invoke-WebRequest { throw 'Unexpected dispatch.' }

            {
                Invoke-PurviewProxyRequest -Uri 'https://example.test/apiproxy/adtsch/AuditLogSearch' -WebSession $session -Headers @{
                    'x-ms-continuationtoken' = 'synthetic-token'
                } -ErrorAction SilentlyContinue
            } | Should -Throw '*may only be sent to the Purview audit history endpoint*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'suppresses the web debug stream when a continuation token is sent' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'Audit' }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                Write-Debug 'synthetic-audit-wire-token'
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"pageResult":[]}'
                }
            }

            $output = @(Get-PurviewAuditSearchResult -ContinuationToken 'synthetic-audit-wire-token' -Debug 5>&1)
            $output | Should -HaveCount 1
            $output[0].RecordCount | Should -Be 0
            ($output | Out-String) | Should -Not -Match 'synthetic-audit-wire-token'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $Headers['x-ms-continuationtoken'] -ceq 'synthetic-audit-wire-token' -and
                $WebSession -ne $script:purviewPortalSession -and $MaximumRedirection -eq 0
            }
        }
    }
}

Describe 'Audit continuation at a cross-origin redirect' {
    It 'keeps both fake headers at the original HTTPS endpoint when Location uses <RedirectScheme>' -ForEach @(
        @{ RedirectScheme = 'https' }
        @{ RedirectScheme = 'http' }
    ) {
        $request = {
            param($ManifestPath, $LoopbackUri)

            $module = Import-Module $ManifestPath -PassThru -ErrorAction Stop
            & $module {
                param($OriginUri)
                $script:SyntheticAuditOrigin = $OriginUri
                $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-tenant' }
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $script:purviewPortalSession.MaximumRedirection = 7
                $script:purviewPortalSession.Cookies.Add(
                    [uri]'https://purview.microsoft.com/', [System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic-audit-xsrf-canary')
                )
                function script:Test-PurviewConnectionRefreshRequired { $false }
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $Headers, $WebSession, $MaximumRedirection, $MaximumRetryCount,
                        $AllowInsecureRedirect, $SkipHttpErrorCheck)
                    if ($Uri -ne 'https://purview.microsoft.com/apiproxy/adtsch/AuditLogSearch?pageSize=150') {
                        throw 'Unexpected origin in the synthetic request.'
                    }
                    $PSBoundParameters.Uri = $script:SyntheticAuditOrigin
                    Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -NoProxy -SkipCertificateCheck -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
                }

                $previousErrors = @($global:Error)
                $token = 'synthetic-audit-continuation-canary'
                $failure = $null
                $page = $null
                try {
                    $page = Get-PurviewAuditSearchResult -ContinuationToken $token -Debug -ErrorAction SilentlyContinue
                }
                catch {
                    $failure = $_
                }
                $history = $global:Error | Where-Object { $previousErrors -notcontains $_ }
                $diagnostics = @($history | ForEach-Object { Get-Error -InputObject $_ })
                if ($failure) { $diagnostics += Get-Error -InputObject $failure }
                [pscustomobject]@{
                    Failure          = $failure.Exception.Message
                    ReturnedPage     = $null -ne $page
                    DiagnosticCanary = ($diagnostics | Out-String) -match 'synthetic-audit-(?:xsrf|continuation|redirect|body)-canary'
                    RequestInHistory = [bool]($history | Where-Object { $_.TargetObject -is [System.Net.Http.HttpRequestMessage] })
                    SharedToken      = $script:purviewPortalSession.Headers.ContainsKey('x-ms-continuationtoken')
                    SharedRedirects  = $script:purviewPortalSession.MaximumRedirection
                }
            } $LoopbackUri
        }

        $origin = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $destination = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        $rsa = [System.Security.Cryptography.RSA]::Create(2048)
        $cert = $null
        $client = $null
        try {
            $certificateRequest = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
                'CN=localhost', $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
                [System.Security.Cryptography.RSASignaturePadding]::Pkcs1
            )
            $cert = $certificateRequest.CreateSelfSigned([datetimeoffset]::UtcNow.AddMinutes(-1), [datetimeoffset]::UtcNow.AddMinutes(5))
            $origin.Start()
            $destination.Start()
            $location = '{0}://127.0.0.1:{1}/synthetic-audit-redirect-canary' -f $RedirectScheme, $destination.LocalEndpoint.Port
            $uri = 'https://127.0.0.1:{0}/history' -f $origin.LocalEndpoint.Port
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($request.ToString()).AddArgument($manifest).AddArgument($uri)
            $pending = $runner.BeginInvoke()
            $timeout = [timespan]::FromSeconds(12)
            $client = $origin.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
            $stream = [System.Net.Security.SslStream]::new($client.GetStream())
            try {
                $stream.AuthenticateAsServerAsync($cert).WaitAsync($timeout).GetAwaiter().GetResult()
                $stream.ReadTimeout = 5000
                $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
                try {
                    $reader.ReadLine() | Should -Be 'GET /history HTTP/1.1'
                    $headers = @{}
                    while ($line = $reader.ReadLine()) {
                        $key, $value = $line -split ':', 2
                        $headers[$key] = $value.Trim()
                    }
                    $headers['x-ms-continuationtoken'] | Should -BeExactly 'synthetic-audit-continuation-canary'
                    $headers['x-xsrf-token'] | Should -BeExactly 'synthetic-audit-xsrf-canary'
                }
                finally {
                    $reader.Dispose()
                }

                $body = 'synthetic-audit-body-canary'
                $lineEnd = [string][char]13 + [char]10
                $response = @('HTTP/1.1 307 Temporary Redirect', "Location: $location", "Content-Length: $($body.Length)", 'Connection: close', '', $body) -join $lineEnd
                $bytes = [System.Text.Encoding]::ASCII.GetBytes($response)
                $stream.Write($bytes, 0, $bytes.Length)
            }
            finally {
                $stream.Dispose()
            }

            $pending.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
            $result = @($runner.EndInvoke($pending))
            $destination.Pending() | Should -BeFalse
            $origin.Pending() | Should -BeFalse
            $result | Should -HaveCount 1
            $result[0].ReturnedPage | Should -BeFalse
            $result[0].Failure | Should -Match 'Connect-PurviewPortal.*retry from the first page.*HTTP 307'
            $result[0].DiagnosticCanary | Should -BeFalse
            $result[0].RequestInHistory | Should -BeFalse
            $result[0].SharedToken | Should -BeFalse
            $result[0].SharedRedirects | Should -Be 7
            ($runner.Streams.Debug.Message -join ' ') | Should -Not -Match 'synthetic-audit-(?:xsrf|continuation|redirect|body)-canary'
        }
        finally {
            if ($client) { $client.Dispose() }
            $origin.Stop()
            $destination.Stop()
            $runner.Dispose()
            if ($cert) { $cert.Dispose() }
            $rsa.Dispose()
        }
    }
}

Describe 'Purview audit search job lookup' {
    BeforeEach {
        $jobGuid = 'aaaaaaaa-1111-4111-8111-111111111111'
        $requestGuid = 'bbbbbbbb-2222-4222-8222-222222222222'
        $row = [pscustomobject]@{
            jobId = $jobGuid.ToUpperInvariant()
            requestId = $requestGuid
            status = 'Succeeded'
            totalItemCount = 0
            createdTimeUtc = '2026-12-28T01:00:00Z'
            completedTimeUtc = '2026-12-28T01:02:00Z'
            request = '{"query":"private-canary"}'
            searchUser = 'private-canary'
            errorMessage = $null
        }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @($row); auditSearchRequestMetadata = 'private-canary' }
        }
    }

    It 'reads only history and returns a safe typed job after an exact opaque continuation' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ jobId = $requestGuid; requestId = $jobGuid })
                continuationToken = 'private-canary+/%2b=='
                totalCount = 0
                totalPages = 0
            }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq '' }

        $job = Get-PurviewAuditSearchJob -JobId ([guid]$jobGuid) -TenantId synthetic -PageSize 1 -MaxPages 2
        $job.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.AuditSearchJob'
        $job.JobId | Should -BeOfType ([guid])
        $job.JobId | Should -Be ([guid]$jobGuid)
        $job.RequestId | Should -BeOfType ([guid])
        $job.RequestId | Should -Be ([guid]$requestGuid)
        $job.Status | Should -BeExactly Succeeded
        $job.TotalItemCount | Should -Be 0
        $job.CreatedTimeUtc.Kind | Should -Be 'Utc'
        $job.CompletedTimeUtc | Should -Be ([datetime]'2026-12-28T01:02:00Z')
        $job.PSObject.Properties.Name | Should -Be @('JobId','RequestId','Status','TotalItemCount','CreatedTimeUtc','CompletedTimeUtc')
        ($job | ConvertTo-Json) | Should -Not -Match 'canary'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $Name -eq 'GetAuditLogSearch' -and $TenantId -eq 'synthetic' -and $PlaceholderValues.PageSize -eq 1
        }
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Headers['x-ms-continuationtoken'] -ceq 'private-canary+/%2b=='
        }
    }

    It 'rejects a mixed page by default and redacts only failed job text on a copy when requested' {
        $failed = [pscustomobject]@{
            jobId = $requestGuid
            requestId = $jobGuid
            status = 'Failed'
            errorMessage = 'failed-job-canary'
        }
        $envelope = [pscustomobject]@{
            pageResult = @($failed, $row)
            auditSearchRequestMetadata = [pscustomobject]@{ state = 'synthetic' }
            totalCount = 2
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $envelope }

        { Get-PurviewAuditSearchResult } | Should -Throw -ErrorId 'PurviewAuditSearchResponseInvalid*'
        $page = Get-PurviewAuditSearchResult -RedactFailedJobErrors
        $page.RecordCount | Should -Be 2
        $page.TotalCount | Should -Be 2
        $page.AuditSearchRequestMetadata.state | Should -BeExactly 'synthetic'
        [object]::ReferenceEquals($row, $page.Records[1]) | Should -BeTrue
        [object]::ReferenceEquals($envelope, $page.Raw) | Should -BeFalse
        $page.Records[0].errorMessage | Should -BeNullOrEmpty
        $page.Raw.pageResult[0].errorMessage | Should -BeNullOrEmpty
        ($page | Get-PurviewAuditSearchSummary).RecordCount | Should -Be 2
        $failedJob = Get-PurviewAuditSearchJob -JobId $requestGuid
        $failedJob.Status | Should -BeExactly 'Failed'
        $failedJob.TotalItemCount | Should -BeNullOrEmpty
        $neighbor = Get-PurviewAuditSearchJob -JobId $jobGuid
        $neighbor.Status | Should -BeExactly 'Succeeded'
        $neighbor.TotalItemCount | Should -Be 0
        ($page, $failedJob, $neighbor | ConvertTo-Json -Depth 8) | Should -Not -Match 'failed-job-canary'
        $envelope.pageResult[0].errorMessage | Should -BeExactly 'failed-job-canary'
        $failed.errorMessage | Should -BeExactly 'failed-job-canary'
    }

    It 'still rejects <Problem> on a page containing a failed job' -ForEach @(
        @{ Problem = 'service error' }
        @{ Problem = 'nested ErrorData' }
        @{ Problem = 'zero job ID' }
        @{ Problem = 'invalid request ID' }
        @{ Problem = 'array status' }
        @{ Problem = 'object error message' }
    ) {
        $row.status = 'Failed'
        $row.errorMessage = 'failed-job-canary'
        $envelope = [pscustomobject]@{ pageResult = @($row) }
        switch ($Problem) {
            'service error' { $envelope | Add-Member -NotePropertyName errorMessage -NotePropertyValue 'service-canary' }
            'nested ErrorData' { $row | Add-Member -NotePropertyName details -NotePropertyValue ([pscustomobject]@{ ErrorData = 'service-canary' }) }
            'zero job ID' { $row.jobId = [guid]::Empty.ToString() }
            'invalid request ID' { $row.requestId = 'invalid' }
            'array status' { $row.status = @('Failed') }
            'object error message' { $row.errorMessage = [pscustomobject]@{ message = 'service-canary' } }
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $envelope }
        { Get-PurviewAuditSearchResult -RedactFailedJobErrors } | Should -Throw -ErrorId 'PurviewAuditSearchResponseInvalid*'
        $failure = { Get-PurviewAuditSearchJob -JobId $jobGuid } |
            Should -Throw -ExpectedMessage 'Could not read audit search history.*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'canary'
    }

    It 'rejects a nonempty error message on a Succeeded job' {
        $row.errorMessage = 'private-canary'
        $failure = { Get-PurviewAuditSearchJob -JobId $jobGuid } |
            Should -Throw -ExpectedMessage 'Could not read audit search history.*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'canary'
    }

    It 'discards a matched job if the <Change> drifts on page <PageNumber>' -ForEach @(
        @{ Change = 'session'; PageNumber = 1 }
        @{ Change = 'revision'; PageNumber = 1 }
        @{ Change = 'session'; PageNumber = 2 }
        @{ Change = 'revision'; PageNumber = 2 }
    ) {
        $module = Get-Module PurviewInternals
        $saved = & $module { @{ Session = $script:purviewPortalSession; Revision = $script:purviewConnectionRevision } }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            $firstPage = $Headers['x-ms-continuationtoken'] -ceq ''
            if ($firstPage -and $PageNumber -eq 2) {
                return [pscustomobject]@{ pageResult = @($row); continuationToken = 'private-canary' }
            }
            & $module {
                param($Kind)
                if ($Kind -eq 'session') { $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new() }
                else { $script:purviewConnectionRevision = [object]::new() }
            } $Change
            if (-not $firstPage) { return [pscustomobject]@{ pageResult = @() } }
            [pscustomobject]@{ pageResult = @($row); continuationToken = 'private-canary' }
        }
        try {
            $seen = [Collections.Generic.List[object]]::new()
            $failure = { Get-PurviewAuditSearchJob -JobId $jobGuid | ForEach-Object { $seen.Add($_) } } |
                Should -Throw -ExpectedMessage 'Could not read audit search history.*' -PassThru
            $seen.Count | Should -Be 0
            ($failure | Out-String) | Should -Not -Match 'canary'
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times $PageNumber -Exactly
        }
        finally {
            & $module {
                param($Saved)
                if (![object]::ReferenceEquals($script:purviewPortalSession, $Saved.Session)) { $script:purviewPortalSession.Dispose() }
                $script:purviewPortalSession = $Saved.Session
                $script:purviewConnectionRevision = $Saved.Revision
            } $saved
        }
    }

    It 'reports an empty terminal history as no visible match' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ pageResult = @() } }
        { Get-PurviewAuditSearchJob -JobId $jobGuid } | Should -Throw '*No matching job*'
    }

    It 'never treats a request ID as a match' {
        { Get-PurviewAuditSearchJob -JobId $requestGuid } | Should -Throw '*No matching job*'
    }

    It 'keeps unknown counts and completion times null for synthetic <State> jobs' -ForEach @(
        @{ State = 'Pending' }, @{ State = 'Failed' }, @{ State = 'Expired' }
    ) {
        $row.status = $State
        $row.totalItemCount = $null
        $row.completedTimeUtc = $null
        $job = Get-PurviewAuditSearchJob -JobId $jobGuid
        $job.Status | Should -BeExactly $State
        $job.TotalItemCount | Should -BeNullOrEmpty
        $job.CompletedTimeUtc | Should -BeNullOrEmpty
    }

    It 'rejects invalid input before reading history' {
        { Get-PurviewAuditSearchJob -JobId 'private-canary' } | Should -Throw 'Supply a nonempty audit search job GUID.'
        { Get-PurviewAuditSearchJob -JobId ([guid]::Empty) } | Should -Throw
        { Get-PurviewAuditSearchJob -JobId $jobGuid -MaxPages 0 } | Should -Throw
        { Get-PurviewAuditSearchJob -JobId $jobGuid -PageSize 0 } | Should -Throw
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'accepts independently valid IDs even when their values coincide' {
        $row.requestId = $jobGuid
        $job = Get-PurviewAuditSearchJob -JobId $jobGuid
        $job.RequestId | Should -Be $job.JobId
    }

    It 'rejects malformed job and request IDs' {
        $row.requestId = @($requestGuid)
        { Get-PurviewAuditSearchJob -JobId $jobGuid } | Should -Throw '*valid request ID*'
        $row.jobId = 42
        { Get-PurviewAuditSearchJob -JobId $jobGuid } | Should -Throw 'Audit history contained an invalid job ID.'
        $row.jobId = 'private-canary'
        { Get-PurviewAuditSearchJob -JobId $jobGuid } | Should -Throw 'Audit history contained an invalid job ID.'
    }

    It 'leaves malformed status and <Kind> item count null' -ForEach @(
        @{ Kind = 'whole-valued double'; BadStatus = 'In-Progress'; BadCount = [double]42 }
        @{ Kind = 'fractional'; BadStatus = 'Failed: private-canary'; BadCount = 1.5 }
        @{ Kind = 'string'; BadStatus = @('Succeeded'); BadCount = '42' }
    ) {
        $row.status = $BadStatus
        $row.totalItemCount = $BadCount
        $job = Get-PurviewAuditSearchJob -JobId $jobGuid
        $job.JobId | Should -Be ([guid]$jobGuid)
        $job.Status | Should -Be $null
        $job.TotalItemCount | Should -Be $null
    }

    It 'emits the first page match only after reading a clean terminal page' {
        $steps = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            if ($Headers['x-ms-continuationtoken'] -ceq 'next') {
                $steps.Add('terminal')
                return [pscustomobject]@{ pageResult = @() }
            }
            [pscustomobject]@{ pageResult = @($row); continuationToken = 'next' }
        }
        $job = Get-PurviewAuditSearchJob -JobId $jobGuid -MaxPages 2 | ForEach-Object {
            $steps.Add('emitted')
            $_
        }
        $steps | Should -Be @('terminal', 'emitted')
        $job.JobId | Should -Be ([guid]$jobGuid)
    }

    It 'withholds the first match on <Problem>' -ForEach @(
        @{ Problem = 'missing continuation'; Limit = 2; Message = '*Could not read audit search history*'; Calls = 1 }
        @{ Problem = 'same-page duplicate'; Limit = 1; Message = '*Multiple audit history records*'; Calls = 1 }
        @{ Problem = 'limit'; Limit = 1; Message = '*incomplete at the MaxPages limit*'; Calls = 1 }
        @{ Problem = 'cycle'; Limit = 3; Message = '*repeated a continuation token*'; Calls = 2 }
        @{ Problem = 'duplicate'; Limit = 2; Message = '*Multiple audit history records*'; Calls = 2 }
        @{ Problem = 'failure'; Limit = 2; Message = '*Could not read audit search history*'; Calls = 2 }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            if ($Problem -eq 'missing continuation') { return [pscustomobject]@{ pageResult = @($row); hasMorePages = $true } }
            if ($Problem -eq 'same-page duplicate') {
                $duplicate = [pscustomobject]@{ jobId = $jobGuid; requestId = 'cccccccc-3333-4333-8333-333333333333' }
                return [pscustomobject]@{ pageResult = @($row, $duplicate) }
            }
            if ($Headers['x-ms-continuationtoken']) {
                if ($Problem -eq 'failure') { throw 'private-canary' }
                if ($Problem -eq 'cycle') { return [pscustomobject]@{ pageResult = @(); continuationToken = 'private-canary' } }
                return [pscustomobject]@{ pageResult = @([pscustomobject]@{ jobId = $jobGuid }) }
            }
            [pscustomobject]@{ pageResult = @($row); continuationToken = 'private-canary' }
        }
        $emitted = [System.Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewAuditSearchJob -JobId $jobGuid -MaxPages $Limit -ErrorAction Ignore | ForEach-Object { $emitted.Add($_) } } |
            Should -Throw -ExpectedMessage $Message -PassThru
        $emitted | Should -BeNullOrEmpty
        ($failure | Out-String) | Should -Not -Match 'canary'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times $Calls
    }
}
