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

    It 'combines remaining pages while retaining final metadata and raw pages' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ SearchUser = 'first' })
                continuationToken = 'next'
                pageNumber = 1
            }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq 'resume' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                pageResult = @([pscustomobject]@{ SearchUser = 'second' })
                continuationToken = $null
                pageNumber = 2
                currentPageResultCount = 1
            }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq 'next' }

        $result = Get-PurviewAuditSearchResult -ContinuationToken 'resume' -All
        $result.RecordCount | Should -Be 2
        $result.Records.SearchUser | Should -Be @('first', 'second')
        $result.PageNumber | Should -Be 2
        $result.CurrentPageResultCount | Should -Be 1
        $result.HasMorePages | Should -BeFalse
        $result.Raw | Should -HaveCount 2
        ($result | Get-PurviewAuditSearchSummary).UniqueUserCount | Should -Be 2
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'propagates all-page selection to summary, aggregate, and overview' {
        Mock Get-PurviewAuditSearchResult -ModuleName PurviewInternals {
            [pscustomobject]@{ RecordCount = 2; Records = @([pscustomobject]@{ SearchUser = 'first' }, [pscustomobject]@{ SearchUser = 'second' }) }
        } -ParameterFilter { $All }
        Mock Get-PurviewAdminAuditLogConfig -ModuleName PurviewInternals { [pscustomobject]@{ UnifiedAuditLogIngestionEnabled = $true } }
        Mock Get-PurviewAuditStatus -ModuleName PurviewInternals { $true }

        (Get-PurviewAuditSearchSummary -All).UniqueUserCount | Should -Be 2
        @(Get-PurviewAuditEventAggregate -All -By User) | Should -HaveCount 2
        (Get-PurviewAuditOverview -All).SearchSummary.UniqueUserCount | Should -Be 2
        Should -Invoke Get-PurviewAuditSearchResult -ModuleName PurviewInternals -Exactly -Times 3 -ParameterFilter { $All }
    }

    It 'continues after an empty page and keeps Raw an array for one page' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @(); continuationToken = 'next' }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq '' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @([pscustomobject]@{ SearchUser = 'last' }); continuationToken = $null }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq 'next' }

        $result = Get-PurviewAuditSearchResult -All
        $result.RecordCount | Should -Be 1
        $result.Raw | Should -HaveCount 2
        $single = Get-PurviewAuditSearchResult -All -ContinuationToken 'next'
        ,$single.Raw | Should -BeOfType ([object[]])
        $single.Raw | Should -HaveCount 1
    }

    It 'rejects a repeated continuation token without emitting partial results' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @([pscustomobject]@{ SearchUser = 'first' }); continuationToken = 'resume' }
        }
        $partial = @()
        { Get-PurviewAuditSearchResult -All -ContinuationToken 'resume' | ForEach-Object { $partial += $_ } } |
            Should -Throw '*repeated continuation token*'
        $partial | Should -HaveCount 0
    }

    It 'rejects a malformed all-page response without emitting partial results' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ unexpected = 'value' } }
        { Get-PurviewAuditSearchResult -All } | Should -Throw '*expected pageResult envelope*'
    }

    It 'propagates a later audit-page failure without outputting partial results' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ pageResult = @([pscustomobject]@{ SearchUser = 'first' }); continuationToken = 'next' }
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq '' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            throw 'The next audit page failed.'
        } -ParameterFilter { $Headers['x-ms-continuationtoken'] -ceq 'next' }

        $partial = @()
        { Get-PurviewAuditSearchResult -All | ForEach-Object { $partial += $_ } } | Should -Throw '*next audit page failed*'
        $partial | Should -HaveCount 0
    }

    It 'rejects inconsistent local input and disallows mixing it with a request selector' {
        $invalid = [pscustomobject]@{ RecordCount = 2; Records = @() }
        $emptyPage = [pscustomobject]@{ RecordCount = 0; Records = @() }

        { Get-PurviewAuditSearchSummary -InputObject $invalid } | Should -Throw '*page returned by Get-PurviewAuditSearchResult*'
        { $invalid | Get-PurviewAuditSearchSummary } | Should -Throw '*page returned by Get-PurviewAuditSearchResult*'
        { Get-PurviewAuditSearchSummary -InputObject $emptyPage -TenantId 'synthetic-tenant' } | Should -Throw

        $summary = $emptyPage | Get-PurviewAuditSearchSummary
        $summary.RecordCount | Should -Be 0
        $summary.UniqueUserCount | Should -Be 0
        Should -Invoke Get-PurviewAuditPageHeader -ModuleName PurviewInternals -Exactly -Times 0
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
                    function script:Get-PurviewAuditPageHeader {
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
