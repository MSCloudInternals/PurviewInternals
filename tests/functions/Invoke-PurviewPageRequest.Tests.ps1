Describe 'Invoke-PurviewPageRequest' {
    It 'sends the supplied page headers without adding proxy defaults and parses JSON responses' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }

            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"status":"ok"}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -and
                $Headers['x-clientpage'] -eq 'licenseUsage@cbill' -and
                -not $Headers.ContainsKey('tenantid')
            }

            $response = Invoke-PurviewPageRequest -Method Get -Path '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' -Headers @{
                'x-clientpage' = 'licenseUsage@cbill'
            }

            $response.status | Should -Be 'ok'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            Should -Invoke Update-PurviewConnectionSettings -Times 0 -Exactly
        }
    }

    It 'rejects duplicate JSON fields on a later workload page without exposing partial results' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewSessionWebRequest {
                $json = if (($Request.Body | ConvertFrom-Json).WaterMark) {
                    '{"ResultCode":206,"ResultCode":200,"LastPage":true,"ResultData":[]}'
                } else {
                    '{"LastPage":false,"WaterMark":"private-token","ResultData":[{"Workload":"Teams"}]}'
                }
                [pscustomobject]@{ StatusCode = 200; Content = $json; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            $received = [Collections.Generic.List[object]]::new()
            { Search-PurviewActivityExplorer -TenantId 'synthetic' -WorkloadSummary -MaxPages 2 | ForEach-Object { $received.Add($_) } } |
                Should -Throw 'Activity Explorer could not read a usable page. No report was returned.'
            $received.Count | Should -Be 0
            Should -Invoke Invoke-PurviewSessionWebRequest -Times 2 -Exactly
        }
    }

    It 'rejects partial HTTP success only when a complete response is required' {
        InModuleScope PurviewInternals {
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Invoke-PurviewSessionWebRequest {
                [pscustomobject]@{ StatusCode = 206; Content = '{"status":"ok"}'; Headers = @{ 'Content-Type' = 'application/json' } }
            }
            { Invoke-PurviewPageRequest -WebSession $session -Path '/test' -RequireHttp200 } | Should -Throw '*HTTP 200*'
            (Invoke-PurviewPageRequest -WebSession $session -Path '/test').status | Should -BeExactly 'ok'
        }
    }

    It 'terminates Activity Explorer with redacted HTTP 400 diagnostics' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalRequestHeader { @{ 'request-id' = 'synthetic-private-request' } }
            Mock Invoke-WebRequest {
                $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)
                try {
                    $response.Content = [System.Net.Http.StringContent]::new('synthetic-private-body')
                    $response.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse(
                        'Application/Problem+Json; profile="synthetic-private-media"'
                    )
                    $response.Headers.Add('X-MS-Request-ID', 'synthetic-private-request')
                    $response.Headers.Add('x-ms-correlation-id', 'synthetic-private-correlation')
                    $response.Headers.Add('x-unlisted', 'synthetic-private-header')
                    $exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new('synthetic-private-message', $response)
                    $failure = [System.Management.Automation.ErrorRecord]::new($exception, 'WebFixture', 'InvalidOperation', $Uri)
                    $failure.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('synthetic-private-details')
                    throw $failure
                }
                finally {
                    $response.Dispose()
                }
            }

            $before = [datetime]::UtcNow
            $completed = $false
            $failure = try {
                Search-PurviewActivityExplorer -TenantId 'synthetic-private-tenant' -WaterMark 'synthetic-private-watermark' -ErrorAction SilentlyContinue
                $completed = $true
            }
            catch { $_ }
            $after = [datetime]::UtcNow

            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            $completed | Should -BeFalse
            $failure | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Post. HTTP 400.'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            $failure.TargetObject | Should -BeNullOrEmpty
            $failure.ErrorDetails | Should -BeNullOrEmpty
            $diagnostics = $failure.Exception.Data
            $diagnostics.Count | Should -Be 4
            $diagnostics.StatusCode | Should -BeOfType ([int])
            $diagnostics.StatusCode | Should -Be 400
            $diagnostics.ResponseMediaType | Should -BeExactly 'application/problem+json'
            $diagnostics.DispatchUtc | Should -BeOfType ([datetime])
            $diagnostics.DispatchUtc.Kind | Should -Be 'Utc'
            ($diagnostics.DispatchUtc -ge $before -and $diagnostics.DispatchUtc -le $after) | Should -BeTrue
            ($diagnostics.ResponseCorrelationHeaderNames -join ',') | Should -BeExactly 'x-ms-request-id,x-ms-correlation-id'
            ($failure | Out-String) | Should -Not -Match 'synthetic-private|x-unlisted'
            ($diagnostics | ConvertTo-Json -Compress) | Should -Not -Match 'synthetic-private|x-unlisted'
        }
    }

    It 'omits response diagnostics when the transport failure has no response' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw [System.Net.Http.HttpRequestException]::new('synthetic-private-transport') }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $failure = try {
                Invoke-PurviewPageRequest -Uri 'https://example.invalid/?secret=synthetic-private-url' -WebSession $session -RawResponse
            }
            catch { $_ }

            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Get.'
            $failure.Exception.Data.Keys | Should -Be 'DispatchUtc'
            $failure.Exception.Data.DispatchUtc.Kind | Should -Be 'Utc'
            $failure.Exception.InnerException | Should -BeNullOrEmpty
            ($failure | Out-String) | Should -Not -Match 'synthetic-private'
        }
    }

    It 'preserves HTTP 400 with <Case> content type' -ForEach @(
        @{ Case = 'unrecognized'; ContentTypes = @('application/vnd.synthetic-private+json'); Expected = 'other' }
        @{ Case = 'malformed'; ContentTypes = @('application/json; profile="synthetic-private'); Expected = 'other' }
        @{ Case = 'multiple'; ContentTypes = @('application/json', 'text/html'); Expected = 'other' }
        @{ Case = 'missing'; ContentTypes = @(); Expected = $null }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ContentTypes = $ContentTypes; Expected = $Expected } {
            param($ContentTypes, $Expected)
            $fixtureResponse = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)
            $failure = try {
                if ($ContentTypes.Count) {
                    $fixtureResponse.Content.Headers.TryAddWithoutValidation('Content-Type', [string[]]$ContentTypes) | Should -BeTrue
                }
                Mock Invoke-WebRequest {
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Synthetic failure', $fixtureResponse)
                }
                Invoke-PurviewPageRequest -Path '/fixture' -WebSession ([Microsoft.PowerShell.Commands.WebRequestSession]::new())
            }
            catch { $_ }
            finally { $fixtureResponse.Dispose() }

            $failure.FullyQualifiedErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $failure.Exception.Message | Should -BeExactly 'Purview page request failed for Get. HTTP 400.'
            $failure.Exception.Data.StatusCode | Should -Be 400
            $failure.Exception.Data.ResponseMediaType | Should -BeExactly $Expected
            $failure.Exception.Data.Contains('ResponseMediaType') | Should -Be ($null -ne $Expected)
            $failure.Exception.Data.ResponseCorrelationHeaderNames | Should -HaveCount 0
            ($failure.Exception.Data | ConvertTo-Json -Compress) | Should -Not -Match 'synthetic-private'
        }
    }

    It 'preserves <ErrorId> when ownership changes during a failing dispatch' -ForEach @(
        @{ Guard = 'purviewDisconnectEpoch'; ErrorId = 'PurviewPortalDisconnected' }
        @{ Guard = 'purviewConnectionRevision'; ErrorId = 'PurviewPortalConnectionChanged' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Guard = $Guard; ErrorId = $ErrorId } {
            param($Guard, $ErrorId)
            $originalGuard = Get-Variable -Name $Guard -Scope Script -ValueOnly -ErrorAction Ignore
            $originalSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $httpFailure = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)
            Mock Invoke-WebRequest {
                Set-Variable -Name $Guard -Scope Script -Value ([object]::new())
                [Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject]::new(
                    $httpFailure, [timespan]::FromSeconds(5), [System.Threading.CancellationToken]::None
                )
            }

            try {
                $failure = try {
                    Invoke-PurviewPageRequest -Path '/fixture' -SkipConnectionRefresh
                }
                catch { $_ }

                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                $failure.FullyQualifiedErrorId | Should -Be $ErrorId
                $failure.Exception.Message | Should -Match 'A request was already attempted'
                $failure.Exception.Data.Count | Should -Be 0
            }
            finally {
                Set-Variable -Name $Guard -Scope Script -Value $originalGuard
                $script:purviewPortalSession = $originalSession
                $httpFailure.Dispose()
            }
        }
    }
}

Describe 'Activity Explorer page request integration' {
    It 'refreshes an expired XSRF cookie and dispatches only if refresh restores it (restored: <Restored>)' -ForEach @(
        @{ Restored = $true }
        @{ Restored = $false }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Restored = $Restored } {
            param($Restored)

            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = 'synthetic-tenant'
                ClientVersion        = '1.0.2774.1'
                ClientPackageVersion = '1.1.722.14'
            }
            $cookies = $script:purviewPortalSession.Cookies
            $cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-active', '/', 'purview.microsoft.com'))
            $expiredCookie = [Net.Cookie]::new('XSRF-TOKEN', 'synthetic-expired', '/', 'purview.microsoft.com')
            $expiredCookie.Expires = [datetime]::UtcNow.AddHours(-1)
            $cookies.Add($expiredCookie)
            Mock Update-PurviewConnectionSettings {
                if ($Restored) {
                    $cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic%3Afresh', '/', 'purview.microsoft.com'))
                }
            }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"LastPage":true,"ResultData":[]}'
                }
            }

            if ($Restored) {
                $page = Search-PurviewActivityExplorer -AsPage
                $page.HasMorePages | Should -BeFalse
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                    $Method -eq 'Post' -and $Headers['x-xsrf-token'] -ceq 'synthetic:fresh' -and $MaximumRedirection -eq 0
                }
            }
            else {
                { Search-PurviewActivityExplorer -AsPage } | Should -Throw '*does not include the XSRF-TOKEN cookie*'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
            }
            Should -Invoke Update-PurviewConnectionSettings -Times 1 -Exactly
        }
    }

    It 'rejects a top-level singleton JSON array from the page adapter' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '[{"LastPage":true,"ResultData":[]}]'
                }
            }

            { Search-PurviewActivityExplorer -TenantId 'synthetic-tenant' -AsPage } |
                Should -Throw '*usable page with LastPage and ResultData*'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }

    It 'preserves an ISO-shaped watermark when parsing a page' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"LastPage":false,"ResultData":[],"WaterMark":"2026-06-01T00:00:00.000Z"}'
                }
            }

            $page = Search-PurviewActivityExplorer -TenantId 'synthetic-tenant' -AsPage
            $page.NextPageParameters.WaterMark | Should -BeExactly '2026-06-01T00:00:00.000Z'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }
}

Describe 'Activity Explorer error collections with the native web cmdlet' {
    It 'handles <Scenario> at the public boundary' -ForEach @(
        @{ Scenario = 'HTTP 400'; NoResponse = $false }
        @{ Scenario = 'HTTP 200 with unexpected HTML'; NoResponse = $false; UnexpectedHtml = $true }
        @{ Scenario = 'redirect blocked by default'; Redirect = $true; NoResponse = $false }
        @{ Scenario = 'redirect blocked with an XSRF header'; Redirect = $true; IncludeXsrf = $true; NoResponse = $false }
        @{ Scenario = 'connection closed without a response'; NoResponse = $true }
        @{ Scenario = 'connection closed without a response with ErrorAction Stop'; NoResponse = $true; ForceStop = $true }
    ) {
        $invoke = {
            param($ManifestPath, $LoopbackUri, $ForceStop, $IncludeXsrf)

            $module = Import-Module $ManifestPath -PassThru -ErrorAction Stop
            & $module {
                param($LoopbackUri, $ForceStop, $IncludeXsrf)
                $script:pageFixtureUri = $LoopbackUri
                $script:pageFixtureForceStop = $ForceStop
                $script:pageFixtureDispatches = 0
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $script:pageFixtureIncludeXsrf = $IncludeXsrf
                $script:purviewPortalSession.MaximumRedirection = 5
                function script:Test-PurviewConnectionRefreshRequired { $false }
                function script:Get-PurviewPortalRequestHeader {
                    $headers = @{ 'request-id' = 'synthetic-page-request-canary' }
                    if ($script:pageFixtureIncludeXsrf) {
                        $headers['X-XSRF-Token'] = 'synthetic-page-xsrf-canary'
                    }
                    $headers
                }
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param([uri]$Uri, $Method, $WebSession, $Headers, $Body, $ContentType, $MaximumRedirection, [switch]$SkipHttpErrorCheck)
                    $script:pageFixtureDispatches++
                    $PSBoundParameters.Uri = $script:pageFixtureUri + '&' + $Uri.Query.TrimStart('?')
                    if ($script:pageFixtureForceStop) { $PSBoundParameters.ErrorAction = 'Stop' }
                    Microsoft.PowerShell.Utility\Invoke-WebRequest @PSBoundParameters -NoProxy -ConnectionTimeoutSeconds 5 -OperationTimeoutSeconds 5
                }
            } $LoopbackUri $ForceStop $IncludeXsrf

            $before = @($Error)
            $pageErrors = @()
            $failure = $null
            $startTime = [datetime]'2031-04-05T06:07:08Z'
            $endTime = $startTime.AddHours(1)
            $result = try {
                Search-PurviewActivityExplorer -TenantId 'synthetic-page-tenant-canary' -StartTime $startTime -EndTime $endTime -WaterMark 'synthetic-page-watermark-canary' -AsPage -ErrorVariable pageErrors -ErrorAction SilentlyContinue
            }
            catch { $failure = $_ }
            $history = @($Error | Where-Object { $before -notcontains $_ })
            $canary = 'synthetic-page-[a-z]+-canary|2031-04-05T0[67]'
            $rawError = {
                $_.Exception -is [Microsoft.PowerShell.Commands.HttpResponseException] -or
                $_.TargetObject -is [System.Net.Http.HttpRequestMessage] -or
                (Get-Error -InputObject $_ | Out-String) -match $canary
            }
            $nativeError = { $_.FullyQualifiedErrorId -like '*,Microsoft.PowerShell.Commands.InvokeWebRequestCommand' }
            [pscustomobject]@{
                ReturnedResult   = $null -ne $result
                ErrorId          = $failure.FullyQualifiedErrorId
                Status           = $failure.Exception.Data.StatusCode
                MediaType        = $failure.Exception.Data.ResponseMediaType
                CorrelationNames = $failure.Exception.Data.ResponseCorrelationHeaderNames -join ','
                HasDispatchUtc   = $failure.Exception.Data.DispatchUtc -is [datetime]
                RawCaught        = [bool]($failure | Where-Object $rawError)
                RawInVariable    = [bool]($pageErrors | Where-Object $rawError)
                RawInHistory     = [bool]($history | Where-Object $rawError)
                NativeInVariable = [bool]($pageErrors | Where-Object $nativeError)
                NativeInHistory  = [bool]($history | Where-Object $nativeError)
                PublicInVariable = [bool]($pageErrors.FullyQualifiedErrorId -like 'PurviewPageRequestFailed*')
                PublicInHistory  = [bool]($history.FullyQualifiedErrorId -like 'PurviewPageRequestFailed*')
                Dispatches       = & $module { $script:pageFixtureDispatches }
                RedirectLimit    = & $module { $script:purviewPortalSession.MaximumRedirection }
            }
        }

        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        try {
            $listener.Start()
            $uri = 'http://127.0.0.1:{0}/page?fixture=synthetic-page-uri-canary' -f $listener.LocalEndpoint.Port
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($invoke.ToString()).AddArgument($manifest).AddArgument($uri).AddArgument($ForceStop).AddArgument($IncludeXsrf)
            $operation = $runner.BeginInvoke()
            $timeout = [timespan]::FromSeconds(8)
            $client = $listener.AcceptTcpClientAsync().WaitAsync($timeout).GetAwaiter().GetResult()
            try {
                $stream = $client.GetStream()
                $stream.ReadTimeout = 5000
                $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
                try {
                    $requestLine = $reader.ReadLine()
                    $requestLine | Should -BeExactly "POST /page?fixture=synthetic-page-uri-canary&tenantid=synthetic-page-tenant-canary&startTime=2031-04-05T06%3A07%3A08.000Z&endTime=2031-04-05T07%3A07%3A08.000Z&StoreType=DataInsightsKusto HTTP/1.1"
                    $length = 0
                    $wireHeaders = @{}
                    while ($line = $reader.ReadLine()) {
                        if ($line -match '^Content-Length: (\d+)$') { $length = [int]$Matches[1] }
                        $name, $value = $line -split ':\s*', 2
                        $wireHeaders[$name] = $value
                    }
                    $wireHeaders['Content-Type'] | Should -BeExactly 'text/plain'
                    if ($IncludeXsrf) {
                        $wireHeaders['x-xsrf-token'] | Should -BeExactly 'synthetic-page-xsrf-canary'
                    }
                    $length | Should -BeGreaterThan 0
                    $length | Should -BeLessThan 4096
                    $body = [char[]]::new($length)
                    $reader.ReadBlock($body, 0, $length) | Should -Be $length
                }
                finally { $reader.Dispose() }

                if (-not $NoResponse) {
                    $lines = if ($Redirect) {
                        'HTTP/1.1 307 Temporary Redirect', 'Location: /redirected', 'Content-Length: 0', 'Connection: close', '', ''
                    }
                    elseif ($UnexpectedHtml) {
                        $payload = '<!DOCTYPE html><html><body>synthetic-page-body-canary</body></html>'
                        'HTTP/1.1 200 OK', 'Content-Type: text/html; profile="synthetic-page-media-canary"',
                        'X-MS-Request-ID: synthetic-page-correlation-canary', "Content-Length: $($payload.Length)",
                        'Connection: close', '', $payload
                    }
                    else {
                        $payload = 'synthetic-page-body-canary'
                        'HTTP/1.1 400 Bad Request', 'Content-Type: text/plain; profile="synthetic-page-media-canary"',
                        'X-MS-Request-ID: synthetic-page-correlation-canary', "Content-Length: $($payload.Length)",
                        'Connection: close', '', $payload
                    }
                    $bytes = [System.Text.Encoding]::ASCII.GetBytes($lines -join "`r`n")
                    $stream.Write($bytes, 0, $bytes.Length)
                }
            }
            finally { $client.Dispose() }

            $operation.AsyncWaitHandle.WaitOne($timeout) | Should -BeTrue
            $receipt = $runner.EndInvoke($operation)
            $listener.Pending() | Should -BeFalse
            $receipt | Should -HaveCount 1
            $receipt.Dispatches | Should -Be 1
            $receipt.ReturnedResult | Should -BeFalse
            $receipt.ErrorId | Should -Match '^PurviewPageRequestFailed(,|$)'
            $receipt.HasDispatchUtc | Should -BeTrue
            $receipt.RawCaught | Should -BeFalse
            $receipt.PublicInVariable | Should -BeTrue
            $receipt.PublicInHistory | Should -BeTrue
            if ($NoResponse) {
                $receipt.Status | Should -BeNullOrEmpty
                # Ignore does not suppress publication of this native terminating error.
                $receipt.NativeInVariable | Should -BeTrue
                $receipt.NativeInHistory | Should -BeTrue
            }
            else {
                @($receipt.RawInVariable, $receipt.RawInHistory) | Should -Not -Contain $true
                @($receipt.NativeInVariable, $receipt.NativeInHistory) | Should -Not -Contain $true
                if ($Redirect) {
                    $receipt.Status | Should -Be 307
                    $receipt.RedirectLimit | Should -Be 5
                }
                elseif ($UnexpectedHtml) {
                    $receipt.Status | Should -Be 200
                    $receipt.MediaType | Should -BeExactly 'text/html'
                    $receipt.CorrelationNames | Should -BeExactly 'x-ms-request-id'
                }
                else {
                    $receipt.Status | Should -Be 400
                    $receipt.MediaType | Should -BeExactly 'text/plain'
                    $receipt.CorrelationNames | Should -BeExactly 'x-ms-request-id'
                }
            }
        }
        finally {
            $listener.Stop()
            $runner.Dispose()
        }
    }
}
