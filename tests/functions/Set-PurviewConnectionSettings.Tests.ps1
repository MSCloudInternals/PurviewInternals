[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Isolated runspace fixtures expose receipts across invocations.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stand-in commands accept the parameters supplied by the production caller.')]
param()

Describe 'Set-PurviewConnectionSettings' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = $null
            $script:purviewPortalHeaders = $null
            $script:purviewPortalConnection = $null
        }
    }

    It 'creates a reusable connection from an sccauth cookie without validation' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add((New-Object System.Net.Cookie('XSRF-TOKEN', [uri]::EscapeDataString('xsrf-value'), '/', 'purview.microsoft.com')))
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/html' }
                    Content    = '<html></html>'
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $tenantId = '11111111-1111-1111-1111-111111111111'
            $connection = Set-PurviewConnectionSettings -SccAuth 'cookie-value' -TenantId $tenantId -SkipValidation

            $connection.PortalHost | Should -Be 'purview.microsoft.com'
            $connection.TenantId | Should -Be $tenantId
            $connection.ClientVersion | Should -Be '1.0.2774.1'
            $connection.Validated | Should -BeFalse
            (Get-PurviewConnection).TenantId | Should -Be $tenantId
            [uri]::UnescapeDataString([string]$script:purviewPortalSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Value) | Should -Be 'xsrf-value'
        }
    }

    It 'selects a scalar JWT username for <Scenario>' -ForEach @(
        @{ Scenario = 'preferred username takes precedence'; Json = '{"preferred_username":"preferred@example.test","upn":"upn@example.test","unique_name":"unique@example.test"}'; Expected = 'preferred@example.test' }
        @{ Scenario = 'UPN follows whitespace'; Json = '{"preferred_username":"  ","upn":"upn@example.test","unique_name":"unique@example.test"}'; Expected = 'upn@example.test' }
        @{ Scenario = 'unique name follows an array and object'; Json = '{"preferred_username":["array@example.test"],"upn":{"name":"object@example.test"},"unique_name":"unique@example.test"}'; Expected = 'unique@example.test' }
        @{ Scenario = 'missing claims'; Json = '{}' }
        @{ Scenario = 'non-string claims'; Json = '{"preferred_username":["array@example.test"],"upn":{"name":"object@example.test"},"unique_name":123}' }
        @{ Scenario = 'whitespace-only claims'; Json = '{"preferred_username":" ","upn":"","unique_name":"\t"}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Json = $Json; Expected = $Expected } {
            param($Json, $Expected)
            $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
            $detail = Get-PurviewJwtTokenDetail -AccessToken "e30.$encoded.fixture"

            if ($null -eq $Expected) {
                ($null -eq $detail.Username) | Should -BeTrue
            } else {
                ($detail.Username -is [string]) | Should -BeTrue
                $detail.Username | Should -BeExactly $Expected
            }
        }
    }

    It 'stores the scalar JWT username in the active connection' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw 'Unexpected wire request.' }
            Mock Invoke-PurviewPortalRequest {
                if ($Path -like '/api/Auth/getToken?*') {
                    $json = '{"preferred_username":"operator@example.test"}'
                    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
                    return [pscustomobject]@{ Token = "e30.$encoded.fixture" }
                }
                return [pscustomobject]@{ StatusCode = 200 }
            }

            $connection = Set-PurviewConnectionSettingsCore -SccAuth 'synthetic-cookie' -Xsrf 'synthetic-xsrf'

            ($connection.Username -is [string]) | Should -BeTrue
            ($script:purviewPortalConnection.Username -is [string]) | Should -BeTrue
            $username = (Get-PurviewConnection).Username
            ($username -is [string]) | Should -BeTrue
            $username | Should -BeExactly 'operator@example.test'
        }
    }

    It 'captures each connection once in the public OutVariable' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw 'Unexpected wire request.' }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-cookie', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))

            $first = Set-PurviewConnectionSettings -WebSession $session -SkipValidation -OutVariable connections
            $connections.Count | Should -Be 1
            [object]::ReferenceEquals($connections[0], $first) | Should -BeTrue

            $second = Set-PurviewConnectionSettings -WebSession $session -SkipValidation -OutVariable +connections
            $connections.Count | Should -Be 2
            [object]::ReferenceEquals($connections[0], $first) | Should -BeTrue
            [object]::ReferenceEquals($connections[1], $second) | Should -BeTrue
            $second.TenantId = 'fixture-caller-edit'
            $script:purviewPortalConnection.TenantId | Should -Not -Be 'fixture-caller-edit'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'isolates persisted routing for <Scenario>' -ForEach @(
        @{ Scenario = 'an omitted tenant' }
        @{ Scenario = 'an explicit tenant with cookie priming'; SelectTenant = $true; Prime = $true }
        @{ Scenario = 'an omitted tenant with shared headers'; ShareHeaders = $true }
        @{ Scenario = 'a failed candidate after priming with shared headers'; FailValidation = $true; ShareHeaders = $true; Prime = $true }
        @{ Scenario = 'a failed candidate with an empty original user agent'; FailValidation = $true; OriginalUserAgent = '' }
        @{ Scenario = 'a failed candidate with a null original user agent'; FailValidation = $true; OriginalUserAgent = [NullString]::Value }
        @{ Scenario = 'a candidate that receives an HTML sign-in page with HTTP 200'; FailValidation = $true; ReturnHtml = $true }
        @{ Scenario = 'a shared-header candidate that fails before validation'; FailBeforeValidation = $true; ShareHeaders = $true; Prime = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            SelectTenant = [bool]$SelectTenant; FailValidation = [bool]$FailValidation
            ShareHeaders = [bool]$ShareHeaders; Prime = [bool]$Prime; FailBeforeValidation = [bool]$FailBeforeValidation; ReturnHtml = [bool]$ReturnHtml
            OriginalUserAgent = ($OriginalUserAgent ?? 'fixture-original-agent')
        } {
            param($SelectTenant, $FailValidation, $ShareHeaders, $Prime, $FailBeforeValidation, $ReturnHtml, $OriginalUserAgent)
            $failed = $FailValidation -or $FailBeforeValidation

            $oldTenant = '11111111-1111-1111-1111-111111111111'
            $candidateTenant = '22222222-2222-2222-2222-222222222222'
            $previousSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:fixtureCandidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:fixtureCandidate.UserAgent = $OriginalUserAgent
            $originalSessionUserAgent = $script:fixtureCandidate.UserAgent
            if ($OriginalUserAgent -is [NullString]) {
                ($null -eq $originalSessionUserAgent) | Should -BeTrue
            }
            else {
                [object]::Equals($originalSessionUserAgent, $OriginalUserAgent) | Should -BeTrue
            }
            $candidateUserAgent = 'fixture-candidate-agent'
            foreach ($session in @($previousSession, $script:fixtureCandidate)) {
                if ($session -eq $previousSession -or -not $FailBeforeValidation) {
                    $session.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-cookie', '/', 'purview.microsoft.com'))
                }
                if ($session -eq $previousSession -or -not $Prime) {
                    $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
                }
            }
            $script:fixtureValidationRequests = [System.Collections.Generic.List[object]]::new()
            $script:fixtureFailValidation = $FailValidation
            $script:fixtureReturnHtml = $ReturnHtml
            Mock Invoke-WebRequest {
                $path = ([uri]$Uri).AbsolutePath
                # PowerShell applies -Headers to the existing session dictionary.
                foreach ($header in $Headers.GetEnumerator()) {
                    $WebSession.Headers[$header.Key] = [string]$header.Value
                }
                $script:fixtureValidationRequests.Add([pscustomobject]@{
                    Path = $path
                    Headers = [Collections.Generic.Dictionary[string,string]]::new($WebSession.Headers, [StringComparer]::OrdinalIgnoreCase)
                    UsedCandidate = [object]::ReferenceEquals($WebSession, $script:fixtureCandidate)
                    UserAgent = $WebSession.UserAgent
                    UsedOriginalBag = [object]::ReferenceEquals($WebSession.Headers, $script:fixtureOriginalBag)
                    ActiveSessionPreserved = [object]::ReferenceEquals($script:purviewPortalSession, $script:fixturePreviousSession)
                    RetainedProfileVisible = (Get-PurviewConnection -Status).HasRetainedBrowserProfile
                })
                if ($script:fixtureFailValidation -and $path -eq '/api/Auth/getSpaAuthCode') {
                    if ($script:fixtureReturnHtml) {
                        return [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'text/html; charset=utf-8' }; Content = '<html>Sign in</html>' }
                    }
                    throw 'Synthetic candidate failure.'
                }
                if ($path -eq '/') {
                    $WebSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-primed', '/', 'purview.microsoft.com'))
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
            }

            $null = Connect-PurviewPortal -WebSession $previousSession -TenantId $oldTenant -SkipValidation -ErrorAction Stop
            $previousConnection = $script:purviewPortalConnection
            $script:fixturePreviousSession = $previousSession
            $previousBag = $previousSession.Headers
            $previousBag['TeNaNtId'] = $oldTenant
            $previousBag['X-TID'] = $oldTenant
            $previousBag['x-custom-fixture'] = 'synthetic-active-preference'
            if ($ShareHeaders) { $script:fixtureCandidate.Headers = $previousBag }
            else {
                $script:fixtureCandidate.Headers['TeNaNtId'] = $oldTenant
                $script:fixtureCandidate.Headers['X-TID'] = $oldTenant
                $script:fixtureCandidate.Headers['x-custom-fixture'] = 'synthetic-candidate-preference'
            }
            $script:fixtureOriginalBag = $script:fixtureCandidate.Headers
            $originalKeys = $script:fixtureOriginalBag.Keys -join ','
            $previousHeaders = $script:purviewPortalHeaders
            $previousRevision = $script:purviewConnectionRevision
            $previousProfile = @{ Connection = $previousConnection; WebSession = $previousSession }
            $previousCache = @{ Marker = 'synthetic-cache' }
            $script:purviewRetainedBrowserProfile = $previousProfile
            $script:purviewAccessTokenCache = $previousCache

            $parameters = @{ WebSession = $script:fixtureCandidate; UserAgent = $candidateUserAgent; ErrorAction = 'Stop' }
            if ($SelectTenant) { $parameters.TenantId = $candidateTenant }
            if ($failed) {
                if ($FailBeforeValidation) {
                    { Connect-PurviewPortal @parameters } | Should -Throw '*missing the required*'
                }
                else {
                    { Connect-PurviewPortal @parameters } | Should -Throw -ErrorId 'PurviewConnectionValidationFailed*'
                }
                [object]::ReferenceEquals($script:purviewPortalSession, $previousSession) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalConnection, $previousConnection) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalHeaders, $previousHeaders) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewRetainedBrowserProfile, $previousProfile) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewAccessTokenCache, $previousCache) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewConnectionRevision, $previousRevision) | Should -BeTrue
                $script:purviewPortalHeaders['tenantid'] | Should -Be $oldTenant
                $script:purviewPortalHeaders['x-tid'] | Should -Be $oldTenant
                [object]::Equals($script:fixtureCandidate.UserAgent, $originalSessionUserAgent) | Should -BeTrue
            }
            else {
                $connection = Connect-PurviewPortal @parameters
                [object]::ReferenceEquals($script:purviewPortalSession, $script:fixtureCandidate) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalConnection, $connection) | Should -BeFalse
                if ($SelectTenant) { $connection.TenantId | Should -Be $candidateTenant }
                else { $connection.TenantId | Should -BeNullOrEmpty }
                $connection.Username | Should -BeNullOrEmpty
                (Get-PurviewConnection -Status).AccountVerification | Should -Be 'Unknown'
                (Get-PurviewConnection -Status).ResourceTenantVerification | Should -Be 'Unknown'
                $script:fixtureCandidate.UserAgent | Should -BeExactly $candidateUserAgent
            }

            $expectedPaths = @()
            if ($Prime) { $expectedPaths += '/' }
            if (-not $FailBeforeValidation) { $expectedPaths += '/api/v2/auth/GetCachedRoles', '/api/Auth/getSpaAuthCode' }
            if (-not $failed) { $expectedPaths += '/api/Auth/getToken' }
            ($script:fixtureValidationRequests.Path -join ',') | Should -Be ($expectedPaths -join ',')
            foreach ($probe in $script:fixtureValidationRequests) {
                $probe.UsedCandidate | Should -BeTrue
                $probe.UserAgent | Should -BeExactly $candidateUserAgent
                $probe.ActiveSessionPreserved | Should -BeTrue
                $probe.RetainedProfileVisible | Should -BeTrue
                foreach ($headerName in @('tenantid', 'x-tid')) {
                    $probe.Headers.ContainsKey($headerName) | Should -Be $SelectTenant
                    if ($SelectTenant) { $probe.Headers[$headerName] | Should -Be $candidateTenant }
                }
                $probe.UsedOriginalBag | Should -BeFalse
                $probe.Headers['x-custom-fixture'] | Should -Be $script:fixtureOriginalBag['x-custom-fixture']
            }

            [object]::ReferenceEquals($previousSession.Headers, $previousBag) | Should -BeTrue
            ($script:fixtureOriginalBag.Keys -join ',') | Should -BeExactly $originalKeys
            foreach ($headerName in @('tenantid', 'x-tid')) {
                $previousBag[$headerName] | Should -Be $oldTenant
                $script:fixtureOriginalBag[$headerName] | Should -Be $oldTenant
            }
            $previousBag['x-custom-fixture'] | Should -Be 'synthetic-active-preference'
            [object]::ReferenceEquals($script:fixtureCandidate.Headers, $script:fixtureOriginalBag) | Should -Be $failed

            $null = Invoke-PurviewPortalRequest -Path '/api/fixture' -SkipConnectionRefresh -ErrorAction Stop
            $activeRead = $script:fixtureValidationRequests[-1]
            $activeRead.Path | Should -Be '/api/fixture'
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                ([uri]$Uri).AbsolutePath -eq '/api/fixture' -and
                    -not $PesterBoundParameters.ContainsKey('ConnectionTimeoutSeconds') -and
                    -not $PesterBoundParameters.ContainsKey('OperationTimeoutSeconds')
            }
            $activeRead.UsedCandidate | Should -Be (-not $failed)
            foreach ($headerName in @('tenantid', 'x-tid')) {
                $activeRead.Headers.ContainsKey($headerName) | Should -Be ($failed -or $SelectTenant)
                if ($failed) { $activeRead.Headers[$headerName] | Should -Be $oldTenant }
                elseif ($SelectTenant) { $activeRead.Headers[$headerName] | Should -Be $candidateTenant }
            }
            Should -Invoke Invoke-WebRequest -Times $expectedPaths.Count -Exactly -ParameterFilter {
                $ConnectionTimeoutSeconds -eq 20 -and $OperationTimeoutSeconds -eq 20
            }
        }
    }

    It 'preserves distinct custom header values through real request construction for <Scenario>' -ForEach @(
        @{ Scenario = 'a fresh SkipValidation connection' }
        @{ Scenario = 'candidate validation'; ValidateCandidate = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ValidateCandidate = [bool]$ValidateCandidate } {
            param($ValidateCandidate)

            $cmdletType = [Microsoft.PowerShell.Commands.InvokeWebRequestCommand]
            $flags = [Reflection.BindingFlags]'Instance,NonPublic'
            $script:fixturePrepareSession = $cmdletType.GetMethod('PrepareSession', $flags, $null, [type[]]@(), $null)
            $script:fixtureGetRequest = $cmdletType.GetMethod('GetRequest', $flags, $null, [type[]]@([uri], [bool]), $null)
            $script:fixtureRequestHasRedirectParameter = $null -ne $script:fixtureGetRequest
            if (-not $script:fixtureGetRequest) {
                $script:fixtureGetRequest = $cmdletType.GetMethod('GetRequest', $flags, $null, [type[]]@([uri]), $null)
            }
            if (-not $script:fixturePrepareSession -or -not $script:fixtureGetRequest) {
                Set-ItResult -Skipped -Because 'this PowerShell build lacks the known construct-only request methods'
                return
            }

            $script:fixtureConstructedRequests = [Collections.Generic.List[object]]::new()
            Mock Invoke-WebRequest {
                # Stop at HttpRequestMessage construction. The cmdlet pipeline and transport never run.
                $cmdlet = [Microsoft.PowerShell.Commands.InvokeWebRequestCommand]::new()
                $cmdlet.WebSession = $WebSession
                $cmdlet.Headers = $Headers
                $script:fixturePrepareSession.Invoke($cmdlet, @()) | Out-Null
                $arguments = @([uri]$Uri)
                if ($script:fixtureRequestHasRedirectParameter) { $arguments += $false }
                $request = $script:fixtureGetRequest.Invoke($cmdlet, $arguments)
                try {
                    $script:fixtureConstructedRequests.Add([pscustomobject]@{
                        Path = $request.RequestUri.AbsolutePath
                        Values = [string[]]@($request.Headers.GetValues('x-case-fixture'))
                        HasTenant = $request.Headers.Contains('tenantid') -or $request.Headers.Contains('x-tid')
                    })
                }
                finally { $request.Dispose() }

                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
            }

            $previous = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($session in @($previous, $candidate)) {
                $session.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-auth', '/', 'purview.microsoft.com'))
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
            }
            $originalHeaders = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $originalHeaders['X-Case-Fixture'] = 'synthetic-upper'
            $originalHeaders['x-case-fixture'] = 'synthetic-lower'
            $originalHeaders['TeNaNtId'] = 'synthetic-stale'
            $originalHeaders['tenantid'] = 'synthetic-other-stale'
            $originalHeaders['X-Tid'] = 'synthetic-stale'
            $originalHeaders['x-tid'] = 'synthetic-other-stale'
            $candidate.Headers = $originalHeaders

            if ($ValidateCandidate) {
                $null = Connect-PurviewPortal -WebSession $previous -TenantId 'synthetic-previous' -SkipValidation -ErrorAction Stop
                $null = Connect-PurviewPortal -WebSession $candidate -ErrorAction Stop
                ($script:fixtureConstructedRequests.Path -join ',') |
                    Should -Be '/api/v2/auth/GetCachedRoles,/api/Auth/getSpaAuthCode,/api/Auth/getToken'
            }
            else {
                $null = Connect-PurviewPortal -WebSession $candidate -SkipValidation -ErrorAction Stop
                $script:fixtureConstructedRequests.Count | Should -Be 0
                $null = Invoke-PurviewPortalRequest -Path '/api/fixture' -SkipConnectionRefresh -ErrorAction Stop
                ($script:fixtureConstructedRequests.Path -join ',') | Should -Be '/api/fixture'
            }

            foreach ($request in $script:fixtureConstructedRequests) {
                $request.Values | Should -HaveCount 2
                $request.Values | Should -Contain 'synthetic-upper'
                $request.Values | Should -Contain 'synthetic-lower'
                $request.HasTenant | Should -BeFalse
            }
            [object]::ReferenceEquals($candidate.Headers.Comparer, $originalHeaders.Comparer) | Should -BeTrue
            [object]::ReferenceEquals($candidate.Headers, $originalHeaders) | Should -BeFalse
            $originalHeaders.Count | Should -Be 6
        }
    }

    It 'reports only the failed validation stage and restores active state on failed reconnect' {
        InModuleScope PurviewInternals {
            $previousSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $previousConnection = [pscustomobject]@{ Source = 'synthetic prior connection' }
            $previousHeaders = @{ marker = 'prior headers' }
            $previousCache = @{ marker = 'prior cache' }
            $script:purviewPortalSession = $previousSession
            $script:purviewPortalConnection = $previousConnection
            $script:purviewPortalHeaders = $previousHeaders
            $script:purviewAccessTokenCache = $previousCache

            Mock Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'fixture' } }
            Mock Invoke-WebRequest {
                Write-Debug 'private-wire-marker'
                throw 'private-validation-detail-marker'
            }

            $candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $emitted = [System.Collections.Generic.List[object]]::new()
            try {
                Connect-PurviewPortal -WebSession $candidate -Debug -ErrorAction SilentlyContinue 5>&1 |
                    ForEach-Object { $emitted.Add($_) }
            }
            catch {
                $emitted.Add($_)
            }

            ($emitted -join ' ') | Should -Not -Match 'private-(wire|validation-detail)-marker'
            $failure = $emitted[$emitted.Count - 1]
            $failure.FullyQualifiedErrorId.Split(',')[0] | Should -Be 'PurviewConnectionValidationFailed'
            $failure.Exception.Message | Should -Match 'CachedRoles'
            $failure.Exception.Message | Should -Not -Match 'private-validation-detail-marker'
            $failure.TargetObject | Should -BeNullOrEmpty
            [object]::ReferenceEquals($script:purviewPortalSession, $previousSession) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewPortalConnection, $previousConnection) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewPortalHeaders, $previousHeaders) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewAccessTokenCache, $previousCache) | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly
        }
    }

    It 'rejects <AliasMode> through <EntryPoint> with ErrorAction <Action> before mutating active state' -ForEach @(
        @{ AliasMode = 'the active session'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Stop' }
        @{ AliasMode = 'a shared cookie container'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore' }
        @{ AliasMode = 'a shared cookie container'; EntryPoint = 'Set-PurviewConnectionSettings'; Action = 'SilentlyContinue' }
        @{ AliasMode = 'a shared cookie container needing priming'; EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore'; SkipValidation = $true }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $setup = {
            param($Manifest, $AliasMode)
            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            $global:fixtureRequests = 0
            $global:activeSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $global:activeSession.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-active', '/', 'purview.microsoft.com'))
            $global:activeSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
            & $module {
                function script:Invoke-WebRequest {
                    [CmdletBinding()]
                    param($Uri, $Method, $WebSession, $Headers)
                    $global:fixtureRequests++
                    $WebSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-rotation', '/', 'purview.microsoft.com'))
                    [pscustomobject]@{ StatusCode = 200 }
                }
                function script:Invoke-PurviewPortalRequest {
                    [CmdletBinding()]
                    param($Path, [switch]$RawResponse, [switch]$SkipConnectionRefresh)
                    $global:fixtureRequests++
                    throw 'Synthetic validation failure.'
                }
            }

            $null = Connect-PurviewPortal -WebSession $global:activeSession -UserAgent 'synthetic-active-agent' -SkipValidation -ErrorAction Stop
            $global:activeConnection = & $module { $script:purviewPortalConnection }
            $global:activeSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Expired = $true
            $global:candidate = $global:activeSession
            if ($AliasMode -like 'a shared cookie container*') {
                $global:candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $global:candidate.Cookies = $global:activeSession.Cookies
            }
            & $module {
                $script:purviewAccessTokenCache = @{ Marker = 'synthetic-cache' }
                $global:activeHeaders = $script:purviewPortalHeaders
                $global:activeCache = $script:purviewAccessTokenCache
                $global:activeRevision = $script:purviewConnectionRevision
            }
        }

        $runner = [powershell]::Create()
        try {
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).AddArgument($AliasMode).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $call = {
                param($EntryPoint, $Action, $SkipValidation)
                & $EntryPoint -WebSession $global:candidate -UserAgent 'synthetic-candidate-agent' -ErrorAction $Action -SkipValidation:$SkipValidation
            }
            $null = $runner.AddScript($call.ToString()).AddArgument($EntryPoint).AddArgument($Action).AddArgument([bool]$SkipValidation)
            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch { $failure = $_.Exception }

            $errorIds = @($runner.Streams.Error.FullyQualifiedErrorId)
            while ($failure) {
                if ($failure -is [System.Management.Automation.RuntimeException]) {
                    $errorIds += $failure.ErrorRecord.FullyQualifiedErrorId
                }
                $failure = $failure.InnerException
            }

            $runner.Commands.Clear()
            $runner.Streams.Error.Clear()
            $inspection = {
                & (Get-Module PurviewInternals) {
                    [pscustomobject]@{
                        Requests = $global:fixtureRequests
                        CookieChanged = $null -ne $global:activeSession.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN']
                        UserAgentChanged = $global:activeSession.UserAgent -ne 'synthetic-active-agent'
                        SameState = [object]::ReferenceEquals($script:purviewPortalSession, $global:activeSession) -and
                            [object]::ReferenceEquals($script:purviewPortalConnection, $global:activeConnection) -and
                            [object]::ReferenceEquals($script:purviewPortalHeaders, $global:activeHeaders) -and
                            [object]::ReferenceEquals($script:purviewAccessTokenCache, $global:activeCache) -and
                            [object]::ReferenceEquals($script:purviewConnectionRevision, $global:activeRevision)
                    }
                }
            }
            $state = $runner.AddScript($inspection.ToString()).Invoke()[0]
            $state.CookieChanged | Should -BeFalse -Because 'the candidate must not prime the active cookie container'
            $state.UserAgentChanged | Should -BeFalse
            $state.Requests | Should -Be 0
            $state.SameState | Should -BeTrue
            $output | Should -BeNullOrEmpty
            ($errorIds -join ',') | Should -Match 'PurviewReconnectSessionAliased'
        }
        finally { $runner.Dispose() }
    }

    It 'preserves independent sessions, prepared local reconnect, and reuse after disconnect' {
        InModuleScope PurviewInternals {
            Mock Invoke-WebRequest { throw 'Unexpected network request.' }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($candidate in @($session, $replacement)) {
                $candidate.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-cookie', '/', 'purview.microsoft.com'))
                $candidate.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
            }

            $connection = Connect-PurviewPortal -WebSession $session -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $session) | Should -BeTrue

            $connection = Connect-PurviewPortal -WebSession $replacement -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $replacement) | Should -BeTrue

            $localCandidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $localCandidate.Cookies = $replacement.Cookies
            $oldRevision = $script:purviewConnectionRevision
            $null = Connect-PurviewPortal -WebSession $localCandidate -SkipValidation -ErrorAction Stop
            [object]::ReferenceEquals($script:purviewPortalSession, $localCandidate) | Should -BeTrue
            [object]::ReferenceEquals($script:purviewConnectionRevision, $oldRevision) | Should -BeFalse

            $null = Disconnect-PurviewPortal
            $connection = Connect-PurviewPortal -WebSession $localCandidate -SkipValidation -ErrorAction Stop
            $connection.Source | Should -Be 'WebSession'
            [object]::ReferenceEquals($script:purviewPortalSession, $localCandidate) | Should -BeTrue
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }
}

Describe 'Purview connection setup superseded by reconnect' {
    It 'preserves the newer connection after <Stage> (failed: <FailTransport>, reused session: <ReuseCandidate>)' -ForEach @(
        @{ Stage = 'Browser'; FailTransport = $false; ReuseCandidate = $false; ExpectedSends = '' }
        @{ Stage = 'ArtifactBootstrap'; FailTransport = $false; ReuseCandidate = $false; ExpectedSends = 'ArtifactBootstrap' }
        @{ Stage = 'Preparation'; FailTransport = $false; ReuseCandidate = $true; ExpectedSends = '' }
        @{ Stage = 'Priming'; FailTransport = $false; ReuseCandidate = $false; ExpectedSends = 'Priming' }
        @{ Stage = 'CachedRoles'; FailTransport = $false; ReuseCandidate = $false; ExpectedSends = 'CachedRoles' }
        @{ Stage = 'CachedRoles'; FailTransport = $true; ReuseCandidate = $false; ExpectedSends = 'CachedRoles' }
        @{ Stage = 'CachedRoles'; FailTransport = $false; ReuseCandidate = $true; ExpectedSends = 'CachedRoles' }
        @{ Stage = 'CachedRoles'; FailTransport = $true; ReuseCandidate = $true; ExpectedSends = 'CachedRoles' }
        @{ Stage = 'Metadata'; FailTransport = $false; ReuseCandidate = $false; ExpectedSends = 'CachedRoles,SpaAuthCode,Metadata' }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest, $FixtureStage, $FailTransport, $ReuseCandidate)

                class PurviewReconnectHeaderComparer : System.Collections.Generic.IEqualityComparer[string] {
                    static [Action]$OnHash

                    [bool] Equals([string]$Left, [string]$Right) {
                        return [StringComparer]::Ordinal.Equals($Left, $Right)
                    }

                    [int] GetHashCode([string]$Key) {
                        $callback = [PurviewReconnectHeaderComparer]::OnHash
                        if ($callback) {
                            [PurviewReconnectHeaderComparer]::OnHash = $null
                            $callback.Invoke()
                        }
                        return [StringComparer]::Ordinal.GetHashCode($Key)
                    }
                }

                $global:purviewSetupFixture = Import-Module $ModuleManifest -PassThru -ErrorAction Stop
                $global:olderConnectContinued = $false
                & $global:purviewSetupFixture {
                    param($FixtureStage, $FailTransport, $ReuseCandidate)

                    $script:fixtureStage = $FixtureStage
                    $script:fixtureFailTransport = $FailTransport
                    $script:fixtureWire = [System.Collections.Generic.List[object]]::new()
                    $initial = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:fixtureCandidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:fixtureReplacement = if ($ReuseCandidate) {
                        $script:fixtureCandidate
                    }
                    else {
                        [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    }
                    foreach ($session in @($initial, $script:fixtureCandidate, $script:fixtureReplacement)) {
                        if ($session.Cookies.GetCookies('https://purview.microsoft.com/').Count) { continue }
                        $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic-auth', '/', 'purview.microsoft.com'))
                        if ($FixtureStage -ne 'Priming' -or -not [object]::ReferenceEquals($session, $script:fixtureCandidate)) {
                            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
                        }
                    }
                    if ($FixtureStage -eq 'Preparation') {
                        $script:fixtureCandidate.Headers = [System.Collections.Generic.Dictionary[string,string]]::new(
                            [PurviewReconnectHeaderComparer]::new()
                        )
                    }
                    $script:fixtureCandidate.Headers['x-fixture'] = 'original candidate header'
                    $script:fixtureCandidateHeaders = $script:fixtureCandidate.Headers

                    function script:Complete-FixtureReconnect {
                        $null = Connect-PurviewPortal -WebSession $script:fixtureReplacement -TenantId 'fixture-newer' -UserAgent 'fixture-newer-agent' -SkipValidation
                        $script:fixtureWinner = $script:purviewPortalConnection
                        $script:fixtureWinnerHeaders = $script:purviewPortalHeaders
                        $script:fixtureWinnerSessionHeaders = $script:fixtureReplacement.Headers
                        $script:fixtureWinnerRevision = $script:purviewConnectionRevision
                        $script:fixtureWinnerCache = $script:purviewAccessTokenCache
                    }

                    function script:Invoke-PurviewBrowserAuthentication {
                        if ($script:fixtureStage -eq 'ArtifactBootstrap') {
                            return [pscustomobject]@{ EstsAuthCookieValue = 'synthetic-bootstrap' }
                        }
                        if ($script:fixtureStage -ne 'Browser') { throw 'Unexpected browser fixture.' }

                        Complete-FixtureReconnect
                        return [pscustomobject]@{
                            SccAuthCookieValue = 'synthetic-auth'
                            Cookies = @(
                                @{ name = 'sccauth'; value = 'synthetic-auth'; domain = 'purview.microsoft.com'; path = '/' }
                                @{ name = 'XSRF-TOKEN'; value = 'synthetic-xsrf'; domain = 'purview.microsoft.com'; path = '/' }
                            )
                        }
                    }

                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $MaximumRedirection, $ConnectionTimeoutSeconds, $OperationTimeoutSeconds,
                            $MaximumRetryCount, [switch]$SkipHttpErrorCheck)

                        $stage = switch -Wildcard ([string]$Uri) {
                            'https://purview.microsoft.com/' {
                                if ($MaximumRedirection -eq 20) { 'ArtifactBootstrap' } else { 'Priming' }
                            }
                            'https://purview.microsoft.com/api/v2/auth/GetCachedRoles*' { 'CachedRoles' }
                            'https://purview.microsoft.com/api/Auth/getSpaAuthCode' { 'SpaAuthCode' }
                            'https://purview.microsoft.com/api/Auth/getToken*' { 'Metadata' }
                            default { throw 'Unexpected fixture transport.' }
                        }
                        $script:fixtureWire.Add([pscustomobject]@{
                            Stage = $stage
                            MaximumRetryCount = $MaximumRetryCount
                            SkipHttpErrorCheck = [bool]$SkipHttpErrorCheck
                            ConnectionTimeoutSeconds = $ConnectionTimeoutSeconds
                            OperationTimeoutSeconds = $OperationTimeoutSeconds
                        })
                        if ($stage -eq $script:fixtureStage) {
                            Complete-FixtureReconnect
                            if ($stage -eq 'ArtifactBootstrap') {
                                $WebSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic-auth', '/', 'purview.microsoft.com'))
                                $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
                            }
                            if ($script:fixtureFailTransport) { throw 'Synthetic superseded transport failure.' }
                        }
                        return [pscustomobject]@{ StatusCode = 200; Content = '{}'; Headers = @{ 'Content-Type' = 'application/json' } }
                    }

                    $null = Connect-PurviewPortal -WebSession $initial -TenantId 'fixture-initial' -SkipValidation
                    if ($FixtureStage -eq 'Preparation') {
                        [PurviewReconnectHeaderComparer]::OnHash = { Complete-FixtureReconnect }
                    }
                } $FixtureStage $FailTransport $ReuseCandidate

                & $global:purviewSetupFixture {
                    $older = @{ TenantId = 'fixture-older'; UserAgent = 'fixture-older-agent'; ErrorAction = 'Ignore' }
                    if ($script:fixtureStage -in @('Browser', 'ArtifactBootstrap')) {
                        Connect-PurviewPortal @older -SkipValidation
                    }
                    else {
                        Connect-PurviewPortal @older -WebSession $script:fixtureCandidate
                    }
                    $global:olderConnectContinued = $true
                }
            }).AddArgument($manifest).AddArgument($Stage).AddArgument($FailTransport).AddArgument($ReuseCandidate)

            $fixtureOutput = @()
            $fixtureError = $null
            try { $fixtureOutput = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $fixtureError = $_.Exception.InnerException.ErrorRecord
            }

            $runner.Commands.Clear()
            $null = $runner.AddScript({
                & $global:purviewSetupFixture {
                    [pscustomobject]@{
                        Requests = $script:fixtureWire.ToArray()
                        ConnectionPreserved = [object]::ReferenceEquals($script:purviewPortalConnection, $script:fixtureWinner)
                        SessionPreserved = [object]::ReferenceEquals($script:purviewPortalSession, $script:fixtureReplacement)
                        HeadersPreserved = [object]::ReferenceEquals($script:purviewPortalHeaders, $script:fixtureWinnerHeaders)
                        SessionHeadersPreserved = [object]::ReferenceEquals($script:fixtureReplacement.Headers, $script:fixtureWinnerSessionHeaders)
                        CandidateHeadersRestored = [object]::ReferenceEquals($script:fixtureCandidate.Headers, $script:fixtureCandidateHeaders)
                        RevisionPreserved = [object]::ReferenceEquals($script:purviewConnectionRevision, $script:fixtureWinnerRevision)
                        CachePreserved = [object]::ReferenceEquals($script:purviewAccessTokenCache, $script:fixtureWinnerCache)
                        CurrentSelector = $script:purviewPortalConnection.TenantId
                        CurrentUserAgent = $script:fixtureReplacement.UserAgent
                        Continued = $global:olderConnectContinued
                    }
                }
            })
            $receipt = @($runner.Invoke())[0]
            $receipt.ConnectionPreserved | Should -BeTrue
            $receipt.SessionPreserved | Should -BeTrue
            $receipt.HeadersPreserved | Should -BeTrue
            $receipt.SessionHeadersPreserved | Should -BeTrue
            $receipt.CandidateHeadersRestored | Should -Be (-not $ReuseCandidate)
            $receipt.RevisionPreserved | Should -BeTrue
            $receipt.CachePreserved | Should -BeTrue
            $receipt.CurrentSelector | Should -BeExactly 'fixture-newer'
            $receipt.CurrentUserAgent | Should -BeExactly 'fixture-newer-agent'
            ($receipt.Requests.Stage -join ',') | Should -BeExactly $ExpectedSends
            foreach ($request in $receipt.Requests) {
                $request.ConnectionTimeoutSeconds | Should -Be 20
                $request.OperationTimeoutSeconds | Should -Be 20
                if ($request.Stage -eq 'CachedRoles') {
                    $request.MaximumRetryCount | Should -Be 0
                    $request.SkipHttpErrorCheck | Should -BeTrue
                }
            }
            $receipt.Continued | Should -BeFalse
            $fixtureOutput | Should -BeNullOrEmpty
            $fixtureError.FullyQualifiedErrorId | Should -BeLike 'PurviewPortalConnectionChanged*'
            $fixtureError.Exception.Message | Should -Not -Match 'Synthetic superseded transport failure'
        }
        finally { $runner.Dispose() }
    }
}

Describe 'Purview web session reset' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $null = Disconnect-PurviewPortal
            Mock Invoke-WebRequest { throw 'Unexpected request' }
            $fixture = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $fixture.Cookies.Add([Net.Cookie]::new('sccauth','synthetic-auth','/','purview.microsoft.com'))
            $fixture.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN','synthetic%2Bxsrf','/','purview.microsoft.com'))
            $null = Connect-PurviewPortal -WebSession $fixture -SkipValidation -TenantId 'route' -ClientVersion 'custom' -UserAgent 'agent'
            $script:purviewPortalConnection.ClientPackageVersion = 'package'
            $script:purviewRetainedBrowserProfile = @{ Connection = $script:purviewPortalConnection; WebSession = $script:purviewPortalSession }
            $script:purviewConnectionIdentity = @{ marker = 1 }
            $script:purviewAccessTokenCache = @{ marker = 2 }
            $script:purviewAccessTokenCacheFingerprint = 'prior'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    AfterEach {
        InModuleScope PurviewInternals { $null = Disconnect-PurviewPortal }
    }

    It 'validates an independent candidate and uses the new session on the next request' {
        InModuleScope PurviewInternals {
            $old = $script:purviewPortalSession
            $revision = $script:purviewConnectionRevision
            $old.Headers['Authorization'] = 'synthetic-header'
            $old.Cookies.Add([Net.Cookie]::new('extra', 'synthetic-extra', '/', 'purview.microsoft.com'))
            $old.Cookies.Add([Net.Cookie]::new('other', 'synthetic-other', '/', 'example.org'))
            $root = [uri]'https://purview.microsoft.com/'
            $cookie = $old.Cookies.GetCookies($root)['sccauth']
            $cookie.HttpOnly = $true
            $cookie.Secure = $true
            $cookie.Expires = [datetime]::Now.AddHours(1)
            $script:requests = [Collections.Generic.List[object]]::new()
            Mock Invoke-WebRequest {
                $script:requests.Add(@{
                    Session = $WebSession
                    Active = $script:purviewPortalSession
                    Agent = $WebSession.UserAgent
                    Headers = $Headers.Clone()
                    Count = $WebSession.Cookies.Count
                    Auth = $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value
                })
                if ($Uri -like '*/getSpaAuthCode') {
                    $WebSession.Cookies.Add([uri]'https://purview.microsoft.com/', [Net.Cookie]::new('XSRF-TOKEN', 'rotated', '/'))
                    $WebSession.Cookies.Add([Net.Cookie]::new('extra', 'new', '/', 'purview.microsoft.com'))
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{}' }
            }
            $result = @(Connect-PurviewPortal -ResetWebSession -Verbose -Debug *>&1)
            ($result | Out-String) | Should -Not -Match 'synthetic|rotated'
            $result.Count | Should -Be 1
            $result[0].Validated | Should -BeTrue
            $result[0].TenantId | Should -Be 'route'
            $new = $script:purviewPortalSession
            [object]::ReferenceEquals($old, $new) | Should -BeFalse
            [object]::ReferenceEquals($old.Cookies, $new.Cookies) | Should -BeFalse
            [object]::ReferenceEquals($revision, $script:purviewConnectionRevision) | Should -BeFalse
            $script:requests.Count | Should -Be 3
            foreach ($request in $script:requests) {
                [object]::ReferenceEquals($request.Session, $new) | Should -BeTrue
                [object]::ReferenceEquals($request.Active, $old) | Should -BeTrue
                $request.Agent | Should -Be 'agent'
                $request.Headers['x-tid'] | Should -Be 'route'
                $request.Headers['tenantid'] | Should -Be 'route'
                $request.Headers['client-version'] | Should -Be 'custom'
                $request.Headers['x-clientpkgversion'] | Should -Be 'package'
                $request.Auth | Should -Be 'synthetic-auth'
            }
            $script:requests[0].Count | Should -Be 2
            $script:requests[0].Headers['x-xsrf-token'] | Should -Be 'synthetic+xsrf'
            $new.Headers.Count | Should -Be 2
            $new.Cookies.Count | Should -Be 2
            $copy = $new.Cookies.GetCookies($root)['sccauth']
            [object]::ReferenceEquals($cookie, $copy) | Should -BeFalse
            $copy.Secure | Should -BeTrue
            $copy.HttpOnly | Should -BeTrue
            $copy.Expires | Should -Be $cookie.Expires
            $old.Cookies.GetCookies($root)['XSRF-TOKEN'].Value | Should -Be 'synthetic%2Bxsrf'
            $old.Headers['Authorization'] | Should -Be 'synthetic-header'
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
            $script:purviewConnectionIdentity | Should -BeNullOrEmpty
            $script:purviewAccessTokenCache.Count | Should -Be 0
            $script:purviewAccessTokenCacheFingerprint | Should -BeNullOrEmpty
            $null = Invoke-PurviewPortalRequest -Path '/api/example' -SkipConnectionRefresh
            [object]::ReferenceEquals($script:requests[3].Session, $new) | Should -BeTrue
            $script:requests[3].Headers['x-xsrf-token'] | Should -Be 'rotated'
            $script:requests.Clear()
        }
    }

    It 'retains prior state on <stage> failure with <failure>' -ForEach @(
        @{ stage = 'CachedRoles'; failure = 'exception' }
        @{ stage = 'SpaAuthCode'; failure = 'HTML' }
        @{ stage = 'SpaAuthCode'; failure = 'HTTP status' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ stage = $stage; failure = $failure } {
            $prior = @{}
            foreach ($name in 'purviewPortalSession','purviewPortalConnection','purviewPortalHeaders','purviewConnectionRevision',
                'purviewConnectionIdentity','purviewAccessTokenCache','purviewAccessTokenCacheFingerprint','purviewRetainedBrowserProfile') {
                $prior[$name] = Get-Variable -Name $name -Scope Script -ValueOnly
            }
            Mock Invoke-WebRequest {
                $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value = 'changed'
                if ($failure -eq 'exception') { throw 'synthetic-auth' }
                if ($failure -eq 'HTTP status') { return [pscustomobject]@{ StatusCode = 403; Headers = @{}; Content = '{}' } }
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '<html>synthetic-auth</html>' }
            } -ParameterFilter { $Uri -like "*$stage*" }
            Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{}' } } -ParameterFilter { $Uri -notlike "*$stage*" }
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw -ExpectedMessage "Purview connection validation failed at $stage. Reconnect and try again."
            foreach ($name in $prior.Keys) {
                [object]::ReferenceEquals($prior[$name], (Get-Variable -Name $name -Scope Script -ValueOnly)) | Should -BeTrue
            }
            $script:purviewPortalSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Value | Should -Be 'synthetic-auth'
        }
    }

    It 'rejects incomplete or disconnected state before transport' {
        InModuleScope PurviewInternals {
            $session = $script:purviewPortalSession
            $session.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Expired = $true
            $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fallback', '/', 'compliance.microsoft.com'))
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw '*XSRF-TOKEN*'
            $session.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'] | Should -BeNullOrEmpty
            { Connect-PurviewPortal -ResetWebSession:$false } | Should -Throw '*Specify*'
            $null = Disconnect-PurviewPortal
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw '*Not connected*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'rejects conflicting sign-ins before dispatch' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('sccauth', 'different', '/api/Auth', 'purview.microsoft.com'))
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw '*unambiguous*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'rejects a candidate whose sign-in expired during validation' {
        InModuleScope PurviewInternals {
            $old = $script:purviewPortalSession
            Mock Invoke-WebRequest {
                if ($Uri -like '*/getToken?*') {
                    $WebSession.Cookies.GetCookies('https://purview.microsoft.com/')['sccauth'].Expired = $true
                }
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{}' }
            }
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw '*failed at PortalCookies*'
            [object]::ReferenceEquals($old, $script:purviewPortalSession) | Should -BeTrue
        }
    }

    It 'respects <change> during validation' -ForEach @(@{ change = 'disconnect' }, @{ change = 'replacement' }) {
        InModuleScope PurviewInternals -Parameters @{ change = $change } {
            $script:replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($key in "sccauth","XSRF-TOKEN") { $script:replacement.Cookies.Add([Net.Cookie]::new($key,"new","/","purview.microsoft.com")) }
            Mock Invoke-WebRequest {
                if ($change -eq 'disconnect') { $null = Disconnect-PurviewPortal }
                else { $null = Set-PurviewConnectionSettings -WebSession $script:replacement -TenantId replacement -SkipValidation }
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{}' }
            }
            { Connect-PurviewPortal -ResetWebSession } | Should -Throw -ExceptionType ([OperationCanceledException])
            if ($change -eq 'disconnect') { $script:purviewPortalSession | Should -BeNullOrEmpty }
            else { $script:purviewPortalConnection.TenantId | Should -Be 'replacement' }
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }
    }
}
