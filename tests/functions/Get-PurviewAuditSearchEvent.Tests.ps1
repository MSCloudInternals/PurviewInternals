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

        It 'keeps routing private and rejects invalid job IDs' {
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

        It 'rejects out-of-range budgets before history and oversized jobs before events' {
            foreach ($limit in 0,21) {
                { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -MaxPages $limit } | Should -Throw
            }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
            $fixtureJob.totalItemCount = 1838
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -MaxPages 12 } | Should -Throw '*count*'
            $fixtureJob.totalItemCount = 3001
            { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -MaxPages 20 } | Should -Throw '*count*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0 -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
        }

        Context 'Bounded event pages' {
            BeforeEach {
                $fixtureJob.totalItemCount = 301
                $context.Number = 0
                $context.Body = $page
                $context.Label = "Test  label `u{2013} v1. "
                $context.Problem = ''
                Mock Invoke-PurviewProxyRequest {
                    $previous = $context.Number
                    $expected = if ($previous) { "opaque-canary  +/%2b=$previous" }
                    if ($Headers['x-ms-continuationtoken'] -cne $expected -or
                        $AuditEventRequestId -ne [guid]$fixtureJob.requestId -or
                        $Path -cne "/adtsch/auditrecords/$($fixtureJob.requestId)?pageSize=150" -or
                        $Method -cne 'GET' -or -not $RawResponse -or $TenantId -ne $context.Tenant) {
                        throw 'Unexpected event request'
                    }
                    $context.Number++
                    $body = $context.Body
                    $offset = 150 * $previous
                    $size = [Math]::Min(150, $fixtureJob.totalItemCount - $offset)
                    $body.pageResult = @(foreach ($index in 1..$size) {
                        @{
                            recordId = [guid]::NewGuid().ToString()
                            creationDate = '2026-12-28T01:01:00Z'
                            operation = $context.Label
                            recordType = 1
                            auditData = 'private-canary'
                        }
                    })
                    $body.continuationToken = if ($offset + $size -lt $fixtureJob.totalItemCount) {
                        "opaque-canary  +/%2b=$($context.Number)"
                    }
                    if ($previous -eq 0) { $context.FirstId = $body.pageResult[0].recordId }
                    if ($previous -eq 1) {
                        switch ($context.Problem) {
                            'duplicate' { $body.pageResult[149].recordId = $context.FirstId.ToUpperInvariant() }
                            'repeat' { $body.continuationToken = $expected }
                            'early end' { $body.continuationToken = $null }
                            'control' { $body.continuationToken = "opaque-canary`r`n" }
                            'blank' { $body.continuationToken = ' ' }
                            'leading space' { $body.continuationToken = ' opaque-canary' }
                            'trailing space' { $body.continuationToken = 'opaque-canary ' }
                            'tab' { $body.continuationToken = "opaque`tcanary" }
                            'nonbreaking space' { $body.continuationToken = "opaque`u{a0}canary" }
                            'non-ASCII' { $body.continuationToken = "opaque`u{2013}canary" }
                            'DEL' { $body.continuationToken = "opaque`u{7f}canary" }
                            'numeric' { $body.continuationToken = 1 }
                            'header' { $wire.Headers['X-MS-ContinuationToken'] = '' }
                            'oversize' { $body.pageResult += $body.pageResult[0] }
                            'short' { $body.pageResult = $body.pageResult[0..148] }
                            'counter' { $body.pageNumber = 2 }
                            'changed' { $script:purviewConnectionRevision = [object]::new() }
                            'unverified' { $context.Status.AccountVerification = 'Unknown' }
                            'transport' { throw $expected }
                        }
                    }
                    $wire.Content = $body | ConvertTo-Json -Depth 5 -Compress
                    $wire
                } -ParameterFilter { $Path -like '/adtsch/auditrecords/*' }
            }

            It 'reads <Count> records in <Limit> pages with exact opaque tokens and labels' -ForEach @(
                @{ Count = 1838; Limit = 13 }
                @{ Count = 3000; Limit = 20 }
            ) {
                $fixtureJob.totalItemCount = $Count
                $events = @(Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -MaxPages $Limit -Debug -Verbose *>&1)
                $context.Number | Should -Be $Limit
                $events.Count | Should -Be $Count
                $events[0].RecordId | Should -Be ([guid]$context.FirstId)
                $events[-1].Operation | Should -BeExactly $context.Label
                $events[-1].PSObject.Properties.Name | Should -Be @('JobId','RecordId','CreationDateUtc','Operation','RecordType')
                ($events | ConvertTo-Json -Compress) | Should -Not -Match 'canary'
            }

            It 'withholds all rows and stops on second-page <Problem>' -ForEach @(
                foreach ($name in 'duplicate','repeat','early end','control','blank','leading space','trailing space',
                    'tab','nonbreaking space','non-ASCII','DEL','numeric','header','oversize',
                    'short','counter','changed','unverified','transport') { @{ Problem = $name } }
            ) {
                $context.Problem = $Problem
                $emitted = [Collections.Generic.List[object]]::new()
                $failure = { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId -MaxPages 3 -ErrorAction Ignore -Debug -Verbose *>&1 |
                    ForEach-Object { $emitted.Add($_) } } | Should -Throw -PassThru
                $context.Number | Should -Be 2
                $emitted.Count | Should -Be 0
                $failure.ToString() | Should -Not -Match 'canary'
            }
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

            It 'rejects unsafe or malformed operation labels' {
                foreach ($label in ' ', '1test', ' Test', "Test`r", "Test`t", "Test`u{2028}", "Test`u{202e}", 'Test@domain', 'Test{}', ('A' * 129), $null) {
                    $page.pageResult[1].operation = $label
                    $wire.Content = $page | ConvertTo-Json -Depth 5 -Compress
                    { Get-PurviewAuditSearchEvent -JobId $fixtureJob.jobId } | Should -Throw '*incomplete*'
                }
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
                @{ Problem = 'padded timestamp' }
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
                    'padded timestamp' { $last.creationDate = ' 2026-12-28T01:01:00Z ' }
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
            (ConvertFrom-PurviewAuditEventPage -Response $wire -Job $fixtureJob).Events | Should -BeNullOrEmpty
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

Describe 'Purview audit event continuation transport' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $transport = @{ Session = [Microsoft.PowerShell.Commands.WebRequestSession]::new() }
            $requestId = [guid]::NewGuid()
            $transport.Path = "/adtsch/auditrecords/${requestId}?pageSize=150"
            $transport.Headers = @{ 'x-ms-continuationtoken' = 'opaque-canary  +/%2b=' }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Invoke-WebRequest {
                Write-Debug 'opaque-canary'
                [pscustomobject]@{ StatusCode = 302; Headers = @{ Location = 'https://example.test/' } }
            }
        }

        AfterEach { $transport.Session.Dispose() }

        It 'reads 301 events with no initial header, exact interior spaces and an empty terminal string' {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = $transport.Session
            $transport.Tenant = [guid]::NewGuid().ToString()
            $transport.Job = [pscustomobject]@{
                JobId = [guid]::NewGuid()
                RequestId = $requestId
                Status = 'Succeeded'
                CompletedTimeUtc = [datetime]::UtcNow
                TotalItemCount = 301
            }
            $transport.Tokens = [Collections.Generic.List[string]]::new()
            Mock Resolve-PurviewSessionTenantId { $transport.Tenant }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewConnection {
                [pscustomobject]@{ Connected = $true; AccountVerification = 'Verified'; ResourceTenantVerification = 'Verified' }
            }
            Mock Find-PurviewAuditSearchJob { $transport.Job }
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-WebRequest {
                $key = 'x-ms-continuationtoken'
                if ($key -in $WebSession.Headers.psbase.Keys) { throw 'Unexpected inherited token' }
                if ($Headers.ContainsKey($key)) { $transport.Tokens.Add($Headers[$key]) }
                else { $transport.Tokens.Add('<absent>') }
                $number = $transport.Tokens.Count
                $size = if ($number -eq 3) { 1 } else { 150 }
                $body = @{
                    pageNumber = 0; totalPages = 0; pageSize = 0; currentPageResultCount = 0
                    resultIndexOffset = 0; totalCount = 0; auditSearchRequestMetadata = $null
                    continuationToken = @('a b', 'c  d', '')[$number - 1]
                    pageResult = @(foreach ($index in 1..$size) {
                        @{ recordId = [guid]::NewGuid(); creationDate = '2026-12-28T01:01:00Z'; operation = 'Read'; recordType = 1 }
                    })
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = ($body | ConvertTo-Json -Depth 5 -Compress) }
            }
            try {
                $events = @(Get-PurviewAuditSearchEvent -JobId $transport.Job.JobId -MaxPages 4)
                $events.Count | Should -Be 301
                $transport.Tokens | Should -BeExactly @('<absent>', 'a b', 'c  d')
                Should -Invoke Invoke-WebRequest -Exactly -Times 3
            }
            finally { $script:purviewPortalSession = $previousSession }
        }

        It 'sends the registered continuation once on an isolated session and refuses redirects' {
            $failure = {
                Invoke-PurviewRegisteredRoute -Name GetAuditRecords -PlaceholderValues @{ RequestId = $requestId } -RawResponse `
                    -AuditEventRequestId $requestId -Headers $transport.Headers -WebSession $transport.Session -Debug
            } | Should -Throw '*HTTP 302*' -PassThru
            $failure.ToString() | Should -Not -Match 'canary'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $Uri -ceq "https://purview.microsoft.com/apiproxy/adtsch/auditrecords/${requestId}?pageSize=150" -and
                $Headers['x-ms-continuationtoken'] -ceq 'opaque-canary  +/%2b=' -and
                $WebSession -ne $transport.Session -and $MaximumRedirection -eq 0 -and $MaximumRetryCount -eq 0
            }
            $transport.Session.Headers.ContainsKey('x-ms-continuationtoken') | Should -BeFalse
        }

        It 'rechecks verification after proxy preparation before sending the continuation' {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = $transport.Session
            $tenant = [guid]::NewGuid().ToString()
            Mock Resolve-PurviewSessionTenantId { $tenant }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewConnection {
                [pscustomobject]@{ Connected = $true; AccountVerification = 'Unknown'; ResourceTenantVerification = 'Verified' }
            }
            try {
                {
                    Invoke-PurviewRegisteredRoute -Name GetAuditRecords -PlaceholderValues @{ RequestId = $requestId } -RawResponse `
                        -AuditEventRequestId $requestId -TenantId $tenant -Headers $transport.Headers
                } | Should -Throw '*continuation failed*'
                Should -Invoke Get-PurviewConnection -Exactly -Times 1 -ParameterFilter { $Status }
                Should -Invoke Invoke-WebRequest -Exactly -Times 0
            }
            finally { $script:purviewPortalSession = $previousSession }
        }

        It 'rejects unregistered, changed or foreign destinations before dispatch' {
            $options = @{ Headers = $transport.Headers; WebSession = $transport.Session }
            { Invoke-PurviewProxyRequest @options -Path $transport.Path } | Should -Throw '*history endpoint*'
            $options.AuditEventRequestId = $requestId
            foreach ($bad in "$($transport.Path)&extra=1", "$($transport.Path)#fragment", $transport.Path.Replace('150','151'),
                "/adtsch/auditrecords/$([guid]::NewGuid())?pageSize=150", '/adtsch/AuditLogSearch?pageSize=150',
                "https://example.test/apiproxy$($transport.Path)", "http://purview.microsoft.com/apiproxy$($transport.Path)") {
                { Invoke-PurviewProxyRequest @options -Path $bad } | Should -Throw '*destination*'
            }
            { Invoke-PurviewProxyRequest @options -Method Post -Path $transport.Path } | Should -Throw '*destination*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }
}

Describe 'Public audit read dispatch contracts' {
    InModuleScope PurviewInternals {
        BeforeEach {
            $audit = @{
                Original = $script:purviewPortalSession
                Active = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                Replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                Tenant = [guid]::NewGuid().ToString()
                Job = [pscustomobject]@{
                    JobId = [guid]::NewGuid()
                    RequestId = [guid]::NewGuid()
                    Status = 'Succeeded'
                    CompletedTimeUtc = [datetime]::UtcNow
                    TotalItemCount = 0
                }
                History = Get-PurviewRegisteredRoute -Name GetAuditLogSearch | Select-Object *
                Events = Get-PurviewRegisteredRoute -Name GetAuditRecords | Select-Object *
            }
            $script:purviewPortalSession = $audit.Active
            Mock Resolve-PurviewSessionTenantId { $audit.Tenant }
            Mock Get-PurviewConnection {
                [pscustomobject]@{ Connected = $true; AccountVerification = 'Verified'; ResourceTenantVerification = 'Verified' }
            }
            Mock Find-PurviewAuditSearchJob { $audit.Job }
            Mock Get-PurviewPageHeader { @{} }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewRegisteredRoute {
                if ($Name -eq 'GetAuditRecords') { return $audit.Events }
                if ($Name -eq 'GetAuditLogSearch') { return $audit.History }
                throw 'Unexpected route'
            }
            Mock Invoke-WebRequest { throw 'Unexpected dispatch' }
        }

        AfterEach {
            $script:purviewPortalSession = $audit.Original
            $audit.Active.Dispose()
            $audit.Replacement.Dispose()
        }

        It 'rejects <Change> before dispatching <Read>' -ForEach @(
            foreach ($read in 'History','Continuation','Events') {
                foreach ($change in 'surface','method','origin','path','query','refresh','header session','route session','prepared URI','prepared method','prepared session') {
                    @{ Read = $read; Change = $change }
                }
            }
            @{ Read = 'Events'; Change = 'request id' }
        ) {
            $route = if ($Read -eq 'Events') { $audit.Events } else { $audit.History }
            switch ($Change) {
                'surface' { $route.surface = 'Portal' }
                'method' { $route.method = 'POST' }
                'origin' { $route.path = 'https://example.test' + $route.path }
                'path' { $route.path = $route.path.Replace('/adtsch/', '/other/') }
                'query' { $route.path += '&extra=1' }
                'request id' { $route.path = $route.path.Replace('{RequestId}', [guid]::NewGuid().ToString()) }
                'header session' {
                    Mock Get-PurviewPageHeader { $script:purviewPortalSession = $audit.Replacement; @{} }
                }
                'route session' {
                    Mock Get-PurviewRegisteredRoute {
                        $script:purviewPortalSession = $audit.Replacement
                        if ($Name -eq 'GetAuditRecords') { return $audit.Events }
                        return $audit.History
                    }
                }
                'prepared URI' { Mock Set-PurviewWebRequestBody { $Request.Uri += '&extra=1' } }
                'prepared method' { Mock Set-PurviewWebRequestBody { $Request.Method = 'POST' } }
                'prepared session' { Mock Set-PurviewWebRequestBody { $Request.WebSession = $audit.Replacement } }
                'refresh' {
                    Mock Test-PurviewConnectionRefreshRequired { $true }
                    Mock Update-PurviewConnectionSettings { $script:purviewPortalSession = $audit.Replacement }
                }
            }
            $token = if ($Read -eq 'Continuation') { 'synthetic-cursor' } else { '' }
            $failure = {
                if ($Read -eq 'Events') { Get-PurviewAuditSearchEvent -JobId $audit.Job.JobId -ErrorAction Stop }
                else { Get-PurviewAuditSearchResult -TenantId $audit.Tenant -PageSize 37 -ContinuationToken $token -ErrorAction Stop }
            } | Should -Throw -PassThru
            $failure.Exception.Message | Should -Not -Match 'synthetic-cursor|example.test'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
            if ($Change -like 'prepared *') { Should -Invoke Set-PurviewWebRequestBody -Exactly -Times 1 }
            if ($Change -eq 'refresh') { Should -Invoke Update-PurviewConnectionSettings -Exactly -Times 1 }
        }

        It 'sends the requested history page size and only the caller cursor' {
            Mock Invoke-WebRequest {
                # The transport restores session defaults before Pester checks call history.
                if ($WebSession.Headers.ContainsKey('x-ms-continuationtoken')) { throw 'Unexpected inherited token' }
                [pscustomobject]@{ StatusCode = 200; Headers = @{'Content-Type'='application/json'}; Content = '{"pageResult":[]}' }
            }
            $audit.Active.Headers['x-ms-continuationtoken'] = 'stale'
            foreach ($token in '', 'opaque  +/==') {
                (Get-PurviewAuditSearchResult -TenantId $audit.Tenant -PageSize 37 -ContinuationToken $token).RecordCount | Should -Be 0
            }
            Should -Invoke Invoke-WebRequest -Exactly -Times 2 -ParameterFilter {
                $Uri -ceq 'https://purview.microsoft.com/apiproxy/adtsch/AuditLogSearch?pageSize=37' -and $Method -eq 'GET'
            }
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                !$Headers['x-ms-continuationtoken'] -and $WebSession -eq $audit.Active
            }
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $Headers['x-ms-continuationtoken'] -ceq 'opaque  +/==' -and $WebSession -ne $audit.Active
            }
        }
    }
}
