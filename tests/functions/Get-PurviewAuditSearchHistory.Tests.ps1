Describe 'Purview audit search history paging' {
    BeforeEach {
        Mock Get-PurviewAuditPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected audit history request.' }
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
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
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

    It 'clears the sent token from the reusable web session after a request failure' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Invoke-PurviewRegisteredRoute {
                $script:purviewPortalSession.Headers['x-ms-continuationtoken'] = $Headers['x-ms-continuationtoken']
                throw 'Synthetic transport failure'
            }

            { Get-PurviewAuditSearchResult -ContinuationToken 'synthetic-token' } | Should -Throw 'Synthetic transport failure'
            $script:purviewPortalSession.Headers.ContainsKey('x-ms-continuationtoken') | Should -BeFalse
        }
    }
}

Describe 'Audit continuation wire diagnostics' {
    It 'suppresses the web debug stream when a continuation token is sent' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Get-PurviewAuditPageHeader { @{} }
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
                $Headers['x-ms-continuationtoken'] -ceq 'synthetic-audit-wire-token'
            }
        }
    }
}
