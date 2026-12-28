Describe 'Purview audit event read' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $context = @{
                SavedSession = $script:purviewPortalSession
                SavedRevision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewConnectionRevision = [object]::new()
            $context.Tenant = 'cccccccc-3333-4333-8333-333333333333'
            $context.Status = [pscustomobject]@{
                Connected = $true
                AccountVerification = 'Verified'
                ResourceTenantVerification = 'Verified'
            }
            $fixtureJob = [pscustomobject]@{
                jobId = 'aaaaaaaa-1111-4111-8111-111111111111'
                requestId = 'bbbbbbbb-2222-4222-8222-222222222222'
                status = 'Succeeded'
                completedTimeUtc = '2026-12-28T01:02:00Z'
                totalItemCount = 0
                isRecordCountLimitExceeded = $false
            }
            $page = @{
                pageResult = @()
                continuationToken = ''
                pageNumber = 0
                totalPages = 0
                pageSize = 0
                currentPageResultCount = 0
                resultIndexOffset = 0
                totalCount = 0
                auditSearchRequestMetadata = $null
            }
            $wire = [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = ($page | ConvertTo-Json -Compress) }
            Mock Resolve-PurviewSessionTenantId { $context.Tenant }
            Mock Get-PurviewConnection { if (-not $Status) { throw 'Expected local status' }; $context.Status }
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewProxyRequest {
                if ($Path -eq '/adtsch/AuditLogSearch?pageSize=150') {
                    return [pscustomobject]@{ pageResult = @($fixtureJob); continuationToken = '' }
                }
                if ($Path -ceq "/adtsch/auditrecords/$($fixtureJob.requestId)?pageSize=150") { return $wire }
                throw 'Unexpected route'
            }
        }

        AfterEach {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $context.SavedSession
            $script:purviewConnectionRevision = $context.SavedRevision
        }

        It 'only accepts a job ID and never dispatches on invalid input' {
            $parameters = (Get-Command Get-PurviewAuditSearchEvent).Parameters.Keys
            foreach ($name in 'Raw','RequestId','TenantId','WebSession','ContinuationToken','PageSize') {
                $parameters | Should -Not -Contain $name
            }
            { Get-PurviewAuditSearchEvent -JobId ([guid]::Empty) } | Should -Throw '*GUID*'
            { Get-PurviewAuditSearchEvent -JobId 'private-canary' } | Should -Throw '*GUID*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
        }

        It 'emits nothing for a one-page empty job with a null event continuation token' {
            $page.continuationToken = $null
            $wire.Content = $page | ConvertTo-Json -Compress

            @(Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId).Count | Should -Be 0
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { $Path -like '/adtsch/AuditLogSearch*' }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'resolves a second-page job and sends only its request ID on the same tenant' {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    pageResult = @([pscustomobject]@{ jobId = $fixtureJob.requestId; requestId = $fixtureJob.jobId })
                    continuationToken = 'opaque-canary'
                }
            } -ParameterFilter { $Path -like '/adtsch/AuditLogSearch*' -and $Headers['x-ms-continuationtoken'] -ceq '' }

            @(Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -Verbose -Debug *>&1).Count | Should -Be 0
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 3 -ParameterFilter { $TenantId -eq $context.Tenant }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                $Path -ceq "/adtsch/auditrecords/$($fixtureJob.requestId)?pageSize=150" -and $Method -ceq 'GET' -and
                $RawResponse -and -not $Headers.ContainsKey('x-ms-continuationtoken')
            }
        }

        It 'rejects a raised or malformed limit flag only for the event read' {
            foreach ($flag in $true, 'false', 0, $null) {
                $fixtureJob.isRecordCountLimitExceeded = $flag
                { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*limit*'
                (Get-PurviewAuditSearchJob -JobId $fixtureJob.jobId -TenantId $context.Tenant).TotalItemCount | Should -Be 0
            }
            Should -Invoke Invoke-PurviewProxyRequest -Times 0 -Exactly -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'rejects an absent limit flag before requesting events' {
            $fixtureJob.PSObject.Properties.Remove('isRecordCountLimitExceeded')
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*limit*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        Context 'Populated single page' {
            BeforeEach {
                $fixtureJob.totalItemCount = 2
                $page.continuationToken = $null
                $page.pageResult = foreach ($id in 'dddddddd-1111-4111-8111-111111111111','eeeeeeee-2222-4222-8222-222222222222') {
                    @{
                        recordId = $id
                        creationDate = '2026-12-28T01:01:00Z'
                        operation = 'New-ComplianceCase'
                        recordType = 1
                        userId = 'private-canary'
                        auditData = '{private-canary'
                        unrecognizedField = 'private-canary'
                        associatedAdminUnits = 'private-canary'
                        associatedAdminUnitsNames = 'private-canary'
                    }
                }
                $wire.Content = $page | ConvertTo-Json -Depth 5 -Compress
            }

            It 'projects two typed rows despite zero service counters and omits all other fields' {
                $events = @(Get-PurviewAuditSearchEvent -JobId ([guid]$fixtureJob.jobId) -Debug -Verbose *>&1)
                $events.Count | Should -Be 2
                foreach ($eventRow in $events) {
                    $eventRow.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.AuditSearchEvent'
                    $eventRow.PSObject.Properties.Name | Should -Be @('JobId','RecordId','CreationDateUtc','Operation','RecordType')
                    $eventRow.JobId | Should -BeOfType ([guid])
                    $eventRow.JobId | Should -Be ([guid]$fixtureJob.jobId)
                    $eventRow.RecordId | Should -BeOfType ([guid])
                    $eventRow.CreationDateUtc.Kind | Should -Be 'Utc'
                    $eventRow.CreationDateUtc | Should -Be ([datetime]'2026-12-28T01:01:00Z')
                    $eventRow.Operation | Should -BeExactly 'New-ComplianceCase'
                    $eventRow.RecordType | Should -BeOfType ([int])
                    $eventRow.RecordType | Should -Be 1
                }
                $events.RecordId | Should -Be @([guid]$page.pageResult[0].recordId,[guid]$page.pageResult[1].recordId)
                ($events | ConvertTo-Json) | Should -Not -Match 'canary'
            }

            It 'returns all <Size> unique records on one page with a null continuation token' -ForEach @(
                @{ Size = 1 }
                @{ Size = 150 }
            ) {
                $fixtureJob.totalItemCount = $Size
                $template = $page.pageResult[0]
                $page.pageResult = @(foreach ($index in 1..$Size) {
                    $record = $template.Clone()
                    $record.recordId = 'dddddddd-1111-4111-8111-{0:D12}' -f $index
                    $record
                })
                $wire.Content = $page | ConvertTo-Json -Depth 5 -Compress

                $events = @(Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId)
                $events.Count | Should -Be $Size
                $events.RecordId | Should -Be ([guid[]]$page.pageResult.recordId)
                Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                    $Path -like '/adtsch/auditrecords/*'
                }
            }

            It 'withholds every row on <Problem>' -ForEach @(
                @{ Problem = 'duplicate' }
                @{ Problem = 'row error' }
                @{ Problem = 'ambiguous ID' }
                @{ Problem = 'bad ID' }
                @{ Problem = 'missing operation' }
                @{ Problem = 'invalid operation' }
                @{ Problem = 'non UTC date' }
                @{ Problem = 'string type' }
                @{ Problem = 'null row' }
                @{ Problem = 'too few' }
                @{ Problem = 'too many' }
                @{ Problem = 'continuation' }
                @{ Problem = 'contradictory count' }
                @{ Problem = 'limit' }
            ) {
                $last = $page.pageResult[1]
                switch ($Problem) {
                    'duplicate' { $last.recordId = $page.pageResult[0].recordId.ToUpperInvariant() }
                    'row error' { $last.errorMessage = 'private-canary' }
                    'bad ID' { $last.recordId = [guid]::Empty.ToString() }
                    'missing operation' { $last.Remove('operation') }
                    'invalid operation' { $last.operation = "private-canary`n" }
                    'non UTC date' { $last.creationDate = '2026-12-28T01:01:00' }
                    'string type' { $last.recordType = '1' }
                    'null row' { $page.pageResult[1] = $null }
                    'too few' { $fixtureJob.totalItemCount = 3 }
                    'too many' { $fixtureJob.totalItemCount = 1 }
                    'continuation' { $page.continuationToken = 'private-canary' }
                    'contradictory count' { $page.totalCount = 3 }
                    'limit' { $page.isRecordCountLimitExceeded = $true }
                }
                $wire.Content = $page | ConvertTo-Json -Depth 5 -Compress
                if ($Problem -eq 'ambiguous ID') {
                    $wire.Content = $wire.Content.Replace('"recordId":', '"RecordID":"private-canary","recordId":')
                }
                $emitted = [Collections.Generic.List[object]]::new()
                $failure = { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -ErrorAction Ignore |
                    ForEach-Object { $emitted.Add($_) } } | Should -Throw '*incomplete*' -PassThru
                $emitted.Count | Should -Be 0
                $failure.ToString() | Should -Not -Match 'canary'
                Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
            }
        }

        It 'rejects <_> before event dispatch' -ForEach @('Active','Failed','Expired','Pending','Unknown','succeeded',$null) {
            $fixtureJob.status = $_
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*completed job*'
            Should -Invoke Invoke-PurviewProxyRequest -Times 0 -Exactly -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'requires valid completion metadata and a bounded count' {
            $fixtureJob.completedTimeUtc = $null
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*completed job*'
            $fixtureJob.completedTimeUtc = '2026-12-28T01:02:00Z'
            foreach ($count in $null, '0', -1, 151) {
                $fixtureJob.totalItemCount = $count
                { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*count*'
            }
            Should -Invoke Invoke-PurviewProxyRequest -Times 0 -Exactly -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'requires both verification verdicts and a nonempty tenant GUID' {
            foreach ($field in 'AccountVerification','ResourceTenantVerification') {
                $context.Status.$field = 'Unknown'
                { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*verified*'
                $context.Status.$field = 'Verified'
            }
            $context.Tenant = [guid]::Empty.ToString()
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*tenant*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
        }

        It 'stops when account verification changes before the next history page' {
            Mock Invoke-PurviewProxyRequest {
                $context.Status.AccountVerification = 'Mismatch'
                [pscustomobject]@{ pageResult = @($fixtureJob); continuationToken = 'opaque-canary' }
            }
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*verified*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1
        }

        It 'blocks event dispatch when tenant verification expires on the second history response' {
            Mock Invoke-PurviewProxyRequest {
                if ($Headers['x-ms-continuationtoken'] -ceq '') {
                    return [pscustomobject]@{
                        pageResult = @([pscustomobject]@{ jobId = $fixtureJob.requestId; requestId = $fixtureJob.jobId })
                        continuationToken = 'opaque-canary'
                    }
                }
                $context.Status.ResourceTenantVerification = 'Unknown'
                [pscustomobject]@{ pageResult = @($fixtureJob); continuationToken = '' }
            } -ParameterFilter { $Path -like '/adtsch/AuditLogSearch*' }

            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*verified*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 2 -ParameterFilter { $Path -like '/adtsch/AuditLogSearch*' }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq 'opaque-canary' }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'refuses a different job even when the requested ID appears as its request ID' {
            Mock Find-PurviewAuditSearchJob {
                [pscustomobject]@{
                    JobId = [guid]$fixtureJob.requestId
                    RequestId = [guid]$fixtureJob.jobId
                    Status = 'Succeeded'
                    CompletedTimeUtc = [datetime]$fixtureJob.completedTimeUtc
                    TotalItemCount = 0
                }
            }
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*matching*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
        }

        It 'stops if the tenant changes during lookup' {
            Mock Invoke-PurviewProxyRequest {
                $context.Tenant = 'dddddddd-4444-4444-8444-444444444444'
                [pscustomobject]@{ pageResult = @($fixtureJob) }
            }
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*changed*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1
        }

        It 'rejects a replacement connection even if the verified tenant stays the same' {
            Mock Find-PurviewAuditSearchJob {
                $script:purviewConnectionRevision = [object]::new()
            }
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*changed*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
        }

        It 'sanitizes an event transport failure without retrying' {
            Mock Invoke-PurviewProxyRequest { throw 'private-canary' } -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
            $failure = { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*Could not read audit events*' -PassThru
            $failure.ToString() | Should -Not -Match 'private-canary'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        It 'withholds success if verification expires during dispatch' {
            Mock Invoke-PurviewProxyRequest {
                $context.Status.ResourceTenantVerification = 'Unknown'
                $wire
            } -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*verified*'
        }

        It 'rejects an unexpected row without disclosing its contents' {
            $page.pageResult = @(@{ private = 'private-canary' })
            $wire.Content = $page | ConvertTo-Json -Compress
            $failure = { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw "*incomplete or unsupported*" -PassThru
            $failure.ToString() | Should -Not -Match 'private-canary'
        }

        It 'requires every field and integer zero counters' {
            @(ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob).Count | Should -Be 0
            $original = $wire.Content
            foreach ($key in $page.Keys) {
                $copy = $page.Clone()
                $copy.Remove($key)
                $wire.Content = $copy | ConvertTo-Json -Compress
                { ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob } | Should -Throw '*incomplete*'
                if ($page[$key] -is [int]) {
                    foreach ($literal in '1', '0.0', '0.5', '"0"', 'null', 'false') {
                        $prefix = '"{0}":' -f $key
                        $wire.Content = $original.Replace($prefix + '0', $prefix + $literal)
                        $document = [System.Text.Json.JsonDocument]::Parse($wire.Content)
                        try {
                            $document.RootElement.GetProperty($key).GetRawText() | Should -BeExactly $literal
                        }
                        finally { $document.Dispose() }
                        { ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob } | Should -Throw '*incomplete*'
                    }
                }
            }
        }

        It 'rejects malformed, ambiguous, partial and error envelopes' {
            $body = $wire.Content
            foreach ($invalid in 'bad-json', "[$body]", $body.Replace('[]','null'), $body.Replace('[]','[null]'),
                $body.Replace('""','"next"'), $body.Replace('null','{}'), $body.Insert(1,'"error":"private-canary",'),
                $body.Insert(1,'"totalCount":0,')) {
                $wire.Content = $invalid
                { ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob } | Should -Throw '*incomplete*'
            }
            $wire.Content = $body
            $wire.StatusCode = 206
            { ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob } | Should -Throw '*incomplete*'
            $wire.StatusCode = 200
            $wire.Headers['x-ms-continuationtoken'] = 'next'
            { ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob } | Should -Throw '*incomplete*'
        }
    }
}
