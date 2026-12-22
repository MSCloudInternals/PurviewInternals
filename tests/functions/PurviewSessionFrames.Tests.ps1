Describe 'Persistent session defaults during dispatch' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'active' }
            $script:purviewPortalHeaders = @{ tenantid = 'active'; 'x-tid' = 'active' }
            $script:frameIndependent = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($session in $script:purviewPortalSession, $script:frameIndependent) {
                $session.UserAgent = 'baseline-agent'
                $session.Headers['x-extra'] = 'baseline'
                $session.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture', '/', 'purview.microsoft.com'))
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            }
            $script:frameRequests = [Collections.Generic.List[object]]::new()
            $script:frameCallback = $null
            $script:frameOptions = @{}
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest {
                # Use the native merge and request builder only. Never start the
                # cmdlet pipeline or send the constructed HttpRequestMessage.
                $cmdlet = [Microsoft.PowerShell.Commands.InvokeWebRequestCommand]::new()
                $cmdlet.WebSession = $WebSession
                $cmdlet.Headers = $Headers
                $flags = [Reflection.BindingFlags]'Instance,NonPublic'
                $cmdlet.GetType().GetMethod('PrepareSession', $flags).Invoke($cmdlet, @()) | Out-Null
                $build = $cmdlet.GetType().GetMethod('GetRequest', $flags)
                $arguments = @([uri]'https://fixture.invalid/')
                if ($build.GetParameters().Count -eq 2) { $arguments += $false }
                $message = $build.Invoke($cmdlet, $arguments)
                try {
                    $wire = @{}
                    foreach ($entry in $message.Headers) {
                        $wire[$entry.Key] = $entry.Value -join ','
                    }
                    $script:frameRequests.Add([pscustomobject]@{
                        Session = $WebSession
                        Dictionary = $WebSession.Headers
                        Snapshot = [Collections.Generic.Dictionary[string,string]]::new($WebSession.Headers, $WebSession.Headers.psbase.Comparer)
                        Wire = $wire
                        Body = $Body
                        Agent = $WebSession.UserAgent
                        Retry = $MaximumRetryCount
                        Redirect = $MaximumRedirection
                        Depth = $script:purviewRequestFrames.Count
                    })
                    if ($script:frameCallback) { & $script:frameCallback $WebSession $script:frameRequests.Count }
                    [pscustomobject]@{ StatusCode = 200; Content = 'ok'; Headers = @{} }
                }
                finally { $message.Dispose() }
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            if (-not [object]::ReferenceEquals($script:purviewPortalSession, $script:frameIndependent)) {
                $script:purviewPortalSession.Dispose()
            }
            $script:frameIndependent.Dispose()
            $script:frameOptions = $script:frameRequests = $script:frameIndependent = $script:frameCallback = $null
            $script:purviewPortalSession = $script:purviewPortalConnection = $script:purviewPortalHeaders = $null
            $script:purviewRequestFrames.Count | Should -Be 0
        }
    }

    It 'reconnects from persistent defaults with <Scenario>' -ForEach @(
        @{ Scenario = 'successful transport' }
        @{ Scenario = 'failed transport'; Fail = $true }
        @{ Scenario = 'a nested dispatch'; Nested = $true }
        @{ Scenario = 'a newly installed dictionary'; Replace = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Fail = [bool]$Fail; Nested = [bool]$Nested; Replace = [bool]$Replace } {
            $script:frameOptions = @{ Fail = $Fail; Nested = $Nested; Replace = $Replace }
            $script:frameCallback = {
                param($Session, $Index)
                if ($script:frameOptions.Nested -and $Index -eq 1) {
                    $null = Invoke-PurviewRestMethod -Path '/di/nested' -WebSession $Session -Headers @{ 'x-inner' = 'temporary' }
                    return
                }
                if ($script:frameOptions.Replace) {
                    $Session.Headers = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
                    $Session.Headers['x-extra'] = 'new-default'
                    $Session.Headers['x-new'] = 'authoritative'
                }
                $null = Connect-PurviewPortal -WebSession $Session -SkipValidation -TenantId replacement -UserAgent replacement-agent
                if ($script:frameOptions.Fail) { throw 'synthetic transport failure' }
            }
            $session = $script:purviewPortalSession
            $headers = @{ 'x-extra' = 'once'; 'x-only' = 'temporary'; 'User-Agent' = 'once-agent' }
            { Invoke-PurviewRestMethod -WebSession $session -Path '/api/outer' -Headers $headers -TenantId once } |
                Should -Throw '*connection changed*'
            $script:frameRequests[0].Wire['x-extra'] | Should -BeExactly 'once'
            $script:frameRequests[0].Agent | Should -BeExactly 'once-agent'
            $session.Headers['tenantid'] | Should -Be 'replacement'
            $session.Headers['x-tid'] | Should -Be 'replacement'
            $session.UserAgent | Should -Be 'replacement-agent'
            if ($Replace) {
                $session.Headers['x-extra'] | Should -Be 'new-default'
                $session.Headers['x-new'] | Should -Be 'authoritative'
                $session.Headers.Count | Should -Be 4
            }
            else {
                $session.Headers['x-extra'] | Should -Be 'baseline'
                $session.Headers.Count | Should -Be 3
            }
            if ($Nested) { $script:frameRequests[1].Depth | Should -Be 2 }
        }
    }

    It 'unwinds a nested request to the outer dictionary on <Outcome>' -ForEach @(
        @{ Outcome = 'success'; Fail = $false }
        @{ Outcome = 'failure'; Fail = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Fail = $Fail } {
            $session = $script:frameIndependent
            $script:frameOptions.Fail = $Fail
            $original = $session.Headers
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -eq 1) {
                    $outer = $Session.Headers
                    try {
                        $null = Invoke-PurviewRestMethod -WebSession $Session -Path '/di/nested' -Method Post -Body @{ example = 1 }
                    }
                    finally {
                        $script:frameOptions.Restored = [object]::ReferenceEquals($outer, $Session.Headers) -and $Session.UserAgent -eq 'outer-agent'
                    }
                }
                elseif ($script:frameOptions.Fail) { throw 'synthetic nested failure' }
            }
            $headers = @{ 'x-extra' = 'once'; 'User-Agent' = 'outer-agent'; 'Content-Type' = 'application/x-www-form-urlencoded' }
            $invoke = { Invoke-PurviewRestMethod -WebSession $session -Path '/api/outer' -TenantId once -Headers $headers }
            if ($Fail) {
                $invoke | Should -Throw 'Purview portal request failed for Get.'
            }
            else { & $invoke | Should -Be 'ok' }
            $script:frameOptions.Restored | Should -BeTrue
            $script:frameRequests[1].Wire['x-extra'] | Should -Be 'baseline'
            $script:frameRequests[1].Wire.ContainsKey('tenantid') | Should -BeFalse
            $script:frameRequests[1].Agent | Should -Be 'baseline-agent'
            $script:frameRequests[1].Body | Should -BeExactly '{"example":1}'
            [object]::ReferenceEquals($original, $session.Headers) | Should -BeTrue
            $session.UserAgent | Should -Be 'baseline-agent'
        }
    }

    It 'clones <Kind> from independent defaults with shared=<Shared> and override=<Override>' -ForEach @(
        @{ Kind = 'Audit'; Shared = $true; Override = $false }
        @{ Kind = 'Graph'; Shared = $true; Override = $false }
        @{ Kind = 'Audit'; Shared = $false; Override = $false }
        @{ Kind = 'Graph'; Shared = $false; Override = $false }
        @{ Kind = 'Audit'; Shared = $true; Override = $true }
        @{ Kind = 'Graph'; Shared = $true; Override = $true }
        @{ Kind = 'Admin'; Shared = $true; Override = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Kind = $Kind; Shared = $Shared; Override = $Override } {
            $session = $script:frameIndependent
            $session.Headers = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $session.Headers['X-Extra'] = 'upper'
            $session.Headers['x-extra'] = 'lower'
            $session.Headers['TenantId'] = $session.Headers['X-Tid'] = if ($Shared) { 'active' } else { 'own' }
            if ($Shared) { $script:purviewPortalSession.Headers = $session.Headers }
            $session.MaximumRetryCount = 3
            $session.MaximumRedirection = 8
            $session.Proxy = [Net.WebProxy]::new('http://127.0.0.1:1')
            $session.Credentials = [Net.NetworkCredential]::new()
            $script:frameOptions = @{ Kind = $Kind; Override = $Override }
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -ne 1) { return }
                $options = @{ WebSession = $Session; Headers = @{} }
                if ($script:frameOptions.Override) {
                    $options.TenantId = 'selected'
                    $options.Headers['x-tid'] = 'caller'
                }
                switch ($script:frameOptions.Kind) {
                    'Audit' {
                        $options.Headers['x-ms-continuationtoken'] = 'synthetic'
                        $null = Invoke-PurviewProxyRequest -Path '/adtsch/AuditLogSearch' @options
                    }
                    'Graph' {
                        $null = Invoke-PurviewProxyRequest -Path '/msgraph/v1.0/sites' -GraphContinuation @options
                    }
                    'Admin' {
                        $null = Invoke-PurviewAdminApiCommand -WebSession $Session -TenantId selected -AdditionalHeaders $options.Headers -CmdletName Set-PolicyConfig -RefererPath '/' -ClientPage fixture
                    }
                }
            }
            $null = Invoke-PurviewRestMethod -WebSession $session -Path '/api/outer' -TenantId once -Headers @{
                'x-extra' = 'once'; 'User-Agent' = 'once-agent'; 'x-only' = 'temporary'
            }
            $script:frameRequests.Count | Should -Be 2
            $inner = $script:frameRequests[1]
            [object]::ReferenceEquals($inner.Session, $session) | Should -BeFalse
            foreach ($property in 'Cookies', 'Proxy', 'Credentials', 'Certificates') {
                [object]::ReferenceEquals($inner.Session.$property, $session.$property) | Should -BeTrue
            }
            $inner.Agent | Should -Be 'baseline-agent'
            $inner.Retry | Should -Be 0
            $inner.Redirect | Should -Be 0
            $inner.Session.MaximumRetryCount | Should -Be 0
            $inner.Session.MaximumRedirection | Should -Be 0
            $inner.Snapshot['X-Extra'] | Should -BeExactly 'upper'
            $inner.Snapshot['x-extra'] | Should -BeExactly 'lower'
            $inner.Wire.ContainsKey('x-only') | Should -BeFalse
            if ($Override) {
                $inner.Wire['x-tid'] | Should -BeExactly 'caller'
                if ($Kind -eq 'Admin') { $inner.Wire.ContainsKey('tenantid') | Should -BeFalse }
                else { $inner.Wire['tenantid'] | Should -BeExactly 'selected' }
            }
            elseif ($Shared) {
                $inner.Wire.ContainsKey('tenantid') | Should -BeFalse
                $inner.Wire.ContainsKey('x-tid') | Should -BeFalse
            }
            else {
                $inner.Wire['tenantid'] | Should -BeExactly 'own'
                $inner.Wire['x-tid'] | Should -BeExactly 'own'
            }
            $session.Headers.Count | Should -Be 4
            $session.MaximumRetryCount | Should -Be 3
            $session.MaximumRedirection | Should -Be 8
        }
    }

    It 'filters a shared dictionary before a direct <Kind> clone even during active dispatch' -ForEach @(
        @{ Kind = 'Audit' }
        @{ Kind = 'Graph' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Kind = $Kind } {
            $active = $script:purviewPortalSession
            $active.Headers['tenantid'] = $active.Headers['x-tid'] = 'active'
            $script:frameIndependent.Headers = $active.Headers
            $script:frameOptions.Clone = {
                if ($script:frameOptions.Kind -eq 'Audit') {
                    Invoke-PurviewProxyRequest -WebSession $script:frameIndependent -Path '/adtsch/AuditLogSearch' -Headers @{ 'x-ms-continuationtoken' = 'synthetic' }
                }
                else {
                    Invoke-PurviewProxyRequest -WebSession $script:frameIndependent -Path '/msgraph/v1.0/sites' -GraphContinuation
                }
            }
            $script:frameOptions.Kind = $Kind
            $null = & $script:frameOptions.Clone
            $script:frameCallback = {
                param($Session, $Index)
                if ([object]::ReferenceEquals($Session, $script:purviewPortalSession) -and $Index -eq 2) {
                    $null = & $script:frameOptions.Clone
                }
            }
            $null = Invoke-PurviewRestMethod -WebSession $active -Path '/api/outer' -TenantId once
            $script:frameRequests.Count | Should -Be 3
            foreach ($request in $script:frameRequests[0,2]) {
                $request.Wire.ContainsKey('tenantid') | Should -BeFalse
                $request.Wire.ContainsKey('x-tid') | Should -BeFalse
                $request.Wire['x-extra'] | Should -Be 'baseline'
            }
            [object]::ReferenceEquals($active.Headers, $script:frameIndependent.Headers) | Should -BeTrue
            $active.Headers['tenantid'] | Should -Be 'active'
        }
    }

    It 'resolves a second session aliasing the live request dictionary during <Operation>' -ForEach @(
        @{ Operation = 'Audit continuation' }
        @{ Operation = 'reconnect' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Operation = $Operation } {
            $active = $script:purviewPortalSession
            $original = $active.Headers
            $original['tenantid'] = $original['x-tid'] = 'active'
            $script:frameIndependent.UserAgent = 'independent-agent'
            $script:frameOptions.Operation = $Operation
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -ne 1) { return }
                $other = $script:frameIndependent
                $other.Headers = $Session.Headers
                if ($script:frameOptions.Operation -eq 'reconnect') {
                    $null = Connect-PurviewPortal -WebSession $other -SkipValidation -TenantId replacement -UserAgent replacement-agent
                }
                else {
                    $null = Invoke-PurviewProxyRequest -WebSession $other -Path '/adtsch/AuditLogSearch' -Headers @{ 'x-ms-continuationtoken' = 'synthetic' }
                }
            }
            $invoke = {
                Invoke-PurviewRestMethod -WebSession $active -Path '/api/outer' -TenantId once -Headers @{
                    'x-extra' = 'override'; 'x-only' = 'temporary'; 'User-Agent' = 'outer-agent'
                }
            }
            try {
                if ($Operation -eq 'reconnect') {
                    $invoke | Should -Throw '*connection changed*'
                    [object]::ReferenceEquals($script:purviewPortalSession, $script:frameIndependent) | Should -BeTrue
                    $observed = $script:frameIndependent.Headers
                    $observed['tenantid'] | Should -Be 'replacement'
                    $observed['x-tid'] | Should -Be 'replacement'
                    $script:frameIndependent.UserAgent | Should -Be 'replacement-agent'
                }
                else {
                    & $invoke | Should -Be 'ok'
                    $observed = $script:frameRequests[1].Wire
                    $observed.ContainsKey('tenantid') | Should -BeFalse
                    $observed.ContainsKey('x-tid') | Should -BeFalse
                    [object]::ReferenceEquals($script:frameIndependent.Headers, $script:frameRequests[0].Dictionary) | Should -BeTrue
                }
                [object]::ReferenceEquals($active.Headers, $original) | Should -BeTrue
                $active.UserAgent | Should -Be 'baseline-agent'
                $script:frameRequests[0].Wire['x-extra'] | Should -Be 'override'
                $script:frameRequests[0].Wire['x-only'] | Should -Be 'temporary'
                @($observed['x-extra'], $observed['x-only']) | Should -Be @('baseline', $null)
                $observed.ContainsKey('x-only') | Should -BeFalse
                if ($Operation -eq 'Audit continuation') {
                    $script:frameRequests[1].Agent | Should -Be 'independent-agent'
                }
            }
            finally {
                if (-not [object]::ReferenceEquals($active, $script:purviewPortalSession)) { $active.Dispose() }
            }
        }
    }

    It 'filters <Source> defaults during a live frame with owner replacement=<Replace>' -ForEach @(
        @{ Source = 'temporary'; Replace = $false }
        @{ Source = 'temporary'; Replace = $true }
        @{ Source = 'persistent'; Replace = $false }
        @{ Source = 'persistent'; Replace = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Source = $Source; Replace = $Replace } {
            $owner = $script:purviewPortalSession
            $original = $owner.Headers
            $original['tenantid'] = $original['x-tid'] = 'active'
            $original['aUtHoRiZaTiOn'] = 'Bearer synthetic-owner'
            $original['Proxy-Authorization'] = 'Basic c3ludGhldGlj'
            $original['Cookie'] = 'fixture=owner'
            $original['x-xsrf-token'] = 'owner-xsrf'
            $original['x-ms-continuationtoken'] = 'owner-continuation'
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            foreach ($name in 'sccauth', 'XSRF-TOKEN') {
                $replacement.Cookies.Add([Net.Cookie]::new($name, 'fixture', '/', 'purview.microsoft.com'))
            }
            $script:frameOptions = @{ Source = $Source; Replace = $Replace; Replacement = $replacement; Original = $original }
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -ne 1) { return }
                $other = $script:frameIndependent
                $other.Headers = if ($script:frameOptions.Source -eq 'temporary') { $Session.Headers } else { $script:frameOptions.Original }
                if ($script:frameOptions.Replace) {
                    $null = Connect-PurviewPortal -WebSession $script:frameOptions.Replacement -SkipValidation -TenantId replacement
                }
                $null = Invoke-PurviewProxyRequest -WebSession $other -Path '/adtsch/AuditLogSearch' -Headers @{ 'x-ms-continuationtoken' = 'caller' }
                $null = Invoke-PurviewProxyRequest -WebSession $other -Path '/msgraph/v1.0/sites' -GraphContinuation -Headers @{ Authorization = 'Bearer synthetic-caller' }
                $null = Connect-PurviewPortal -WebSession $other -SkipValidation -TenantId candidate
                $null = Invoke-PurviewProxyRequest -Path '/di/after-reconnect' -SkipConnectionRefresh
            }
            try {
                { Invoke-PurviewRestMethod -WebSession $owner -Path '/api/outer' } | Should -Throw '*connection changed*'
                $script:frameRequests.Count | Should -Be 4
                $script:frameRequests[0].Wire.Authorization | Should -BeExactly 'Bearer synthetic-owner'
                $audit = $script:frameRequests[1].Wire
                $graph = $script:frameRequests[2].Wire
                $afterReconnect = $script:frameRequests[3].Wire
                $committed = $script:frameIndependent.Headers
                $audit.ContainsKey('Authorization') | Should -BeFalse
                foreach ($headers in $audit, $graph, $committed) {
                    foreach ($key in 'Proxy-Authorization', 'Cookie', 'x-xsrf-token') {
                        $headers.ContainsKey($key) | Should -BeFalse -Because "$key belongs to the owner"
                    }
                    $headers['x-extra'] | Should -Be 'baseline'
                }
                $afterReconnect['x-xsrf-token'] | Should -BeExactly 'fixture'
                $afterReconnect['x-extra'] | Should -Be 'baseline'
                $afterReconnect.ContainsKey('Proxy-Authorization') | Should -BeFalse
                $afterReconnect.ContainsKey('Cookie') | Should -BeFalse
                $audit['x-ms-continuationtoken'] | Should -BeExactly 'caller'
                $graph.Authorization | Should -BeExactly 'Bearer synthetic-caller'
                $graph.ContainsKey('x-ms-continuationtoken') | Should -BeFalse
                foreach ($wire in $audit, $graph) {
                    $wire.ContainsKey('tenantid') | Should -BeFalse
                    $wire.ContainsKey('x-tid') | Should -BeFalse
                }
                foreach ($headers in $committed, $afterReconnect) {
                    $headers.ContainsKey('Authorization') | Should -BeFalse
                    $headers.ContainsKey('x-ms-continuationtoken') | Should -BeFalse
                    $headers['tenantid'] | Should -Be 'candidate'
                    $headers['x-tid'] | Should -Be 'candidate'
                }
                [object]::ReferenceEquals($original, $owner.Headers) | Should -BeTrue
                $original['Authorization'] | Should -BeExactly 'Bearer synthetic-owner'
            }
            finally {
                if (-not [object]::ReferenceEquals($owner, $script:purviewPortalSession)) { $owner.Dispose() }
                if (-not [object]::ReferenceEquals($replacement, $script:purviewPortalSession)) { $replacement.Dispose() }
            }
        }
    }

    It 'keeps persistent defaults with the former owner after replacement and frame unwind' {
        InModuleScope PurviewInternals {
            $owner = $script:purviewPortalSession
            $original = $owner.Headers
            $original['Authorization'] = 'Bearer synthetic-owner'
            $original['tenantid'] = $original['x-tid'] = 'former'
            $borrower = $script:frameIndependent
            $borrower.Headers = $original
            $replacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $replacement.Cookies.Add([Net.Cookie]::new('sccauth', 'fixture', '/', 'purview.microsoft.com'))
            $replacement.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fixture', '/', 'purview.microsoft.com'))
            $script:frameOptions.Replacement = $replacement
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -eq 1 -and [object]::ReferenceEquals($Session, $script:purviewPortalSession)) {
                    $null = Connect-PurviewPortal -WebSession $script:frameOptions.Replacement -TenantId replacement -SkipValidation
                }
            }
            try {
                { Invoke-PurviewRestMethod -WebSession $owner -Path '/api/outer' } | Should -Throw '*connection changed*'
                $script:purviewRequestFrames.Count | Should -Be 0
                $null = Invoke-PurviewProxyRequest -WebSession $borrower -Path '/adtsch/AuditLogSearch' -Headers @{ 'x-ms-continuationtoken' = 'caller' }
                $audit = $script:frameRequests[1].Wire
                @($audit['Authorization'], $audit['tenantid'], $audit['x-tid']) | Should -Be @($null, $null, $null)
                $audit['x-extra'] | Should -Be 'baseline'
                $audit['x-ms-continuationtoken'] | Should -Be 'caller'

                $null = Invoke-PurviewRestMethod -WebSession $owner -Path '/api/reuse'
                $script:frameRequests[2].Wire.Authorization | Should -BeExactly 'Bearer synthetic-owner'
                $script:frameRequests[2].Wire.tenantid | Should -Be 'former'
                $null = Connect-PurviewPortal -WebSession $borrower -TenantId candidate -SkipValidation
                $borrower.Headers.ContainsKey('Authorization') | Should -BeFalse
                $borrower.Headers['tenantid'] | Should -Be 'candidate'
                [object]::ReferenceEquals($owner.Headers, $original) | Should -BeTrue
                $original['Authorization'] | Should -BeExactly 'Bearer synthetic-owner'
                $original['tenantid'] | Should -Be 'former'
            }
            finally {
                foreach ($session in $owner, $replacement) {
                    if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { $session.Dispose() }
                }
            }
        }
    }

    It 'preserves ownership across disconnect and same-session reconnect without matching copies by value' {
        InModuleScope PurviewInternals {
            $owner = $script:purviewPortalSession
            $owner.Headers['Authorization'] = 'Bearer synthetic-owner'
            $null = Connect-PurviewPortal -WebSession $owner -TenantId former -SkipValidation
            $committed = $owner.Headers
            $borrower = $script:frameIndependent
            $borrower.Headers = $committed
            $null = Disconnect-PurviewPortal
            try {
                $null = Invoke-PurviewRestMethod -WebSession $borrower -Path '/api/alias'
                $null = Invoke-PurviewRestMethod -WebSession $owner -Path '/api/owner'
                $null = Connect-PurviewPortal -WebSession $owner -TenantId renewed -SkipValidation
                $null = Invoke-PurviewRestMethod -WebSession $borrower -Path '/api/old-alias'
                $borrower.Headers = [Collections.Generic.Dictionary[string,string]]::new($committed, $committed.psbase.Comparer)
                $null = Invoke-PurviewRestMethod -WebSession $borrower -Path '/api/copy'
                foreach ($request in $script:frameRequests[0,2]) {
                    $request.Wire.ContainsKey('Authorization') | Should -BeFalse
                    $request.Wire.ContainsKey('tenantid') | Should -BeFalse
                    $request.Wire.ContainsKey('x-tid') | Should -BeFalse
                    $request.Wire['x-extra'] | Should -Be 'baseline'
                }
                foreach ($request in $script:frameRequests[1,3]) {
                    $request.Wire.Authorization | Should -BeExactly 'Bearer synthetic-owner'
                    $request.Wire.tenantid | Should -Be 'former'
                }
                $owner.Headers['Authorization'] | Should -BeExactly 'Bearer synthetic-owner'
                $owner.Headers['tenantid'] | Should -Be 'renewed'
                $committed['tenantid'] | Should -Be 'former'
            }
            finally {
                if (-not $script:purviewPortalSession) { $script:purviewPortalSession = $owner }
            }
        }
    }

    It 'keeps independent authorization defaults and applies caller overrides only to that request' {
        InModuleScope PurviewInternals {
            $session = $script:frameIndependent
            $session.Headers = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $session.Headers['aUtHoRiZaTiOn'] = 'Bearer synthetic-owned'
            $session.Headers['x-xsrf-token'] = 'owned-xsrf'
            $null = Invoke-PurviewProxyRequest -WebSession $session -Path '/msgraph/v1.0/sites' -GraphContinuation
            $null = Invoke-PurviewProxyRequest -WebSession $session -Path '/msgraph/v1.0/sites' -GraphContinuation -Headers @{
                Authorization = 'Bearer synthetic-caller'; 'X-XSRF-Token' = 'caller-xsrf'
            }
            $script:frameRequests[0].Wire.Authorization | Should -BeExactly 'Bearer synthetic-owned'
            $script:frameRequests[0].Wire['x-xsrf-token'] | Should -BeExactly 'owned-xsrf'
            $script:frameRequests[1].Wire.Authorization | Should -BeExactly 'Bearer synthetic-caller'
            $script:frameRequests[1].Wire['x-xsrf-token'] | Should -BeExactly 'caller-xsrf'
            $session.Headers['aUtHoRiZaTiOn'] | Should -BeExactly 'Bearer synthetic-owned'
            $session.Headers['x-xsrf-token'] | Should -BeExactly 'owned-xsrf'
        }
    }

    It 'keeps a later Audit continuation clean when an aliased outer request <Outcome>' -ForEach @(
        @{ Outcome = 'returns' }
        @{ Outcome = 'throws' }
        @{ Outcome = 'reconnects the owner' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Outcome = $Outcome } {
            $owner = $script:purviewPortalSession
            $original = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
            $original['TenantId'] = $original['X-Tid'] = 'active'
            $original['X-Extra'] = 'upper'
            $original['x-extra'] = 'baseline'
            $original['Authorization'] = 'Bearer synthetic-owner'
            $original['X-XSRF-Token'] = 'synthetic-owner'
            $owner.Headers = $original
            $script:frameOptions.Outcome = $Outcome
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -ne 1) { return }
                $script:frameIndependent.Headers = $Session.Headers
                if ($script:frameOptions.Outcome -eq 'throws') { throw 'synthetic dispatch failure' }
                if ($script:frameOptions.Outcome -eq 'reconnects the owner') {
                    $null = Connect-PurviewPortal -WebSession $Session -SkipValidation -TenantId replacement -UserAgent replacement-agent
                    $script:frameOptions.Committed = $Session.Headers
                }
            }
            $outer = {
                Invoke-PurviewRestMethod -WebSession $owner -Path '/api/outer' -TenantId once -Headers @{
                    'x-extra' = 'override'; 'x-only' = 'temporary'; 'User-Agent' = 'outer-agent'
                }
            }
            switch ($Outcome) {
                'returns' { & $outer | Should -Be 'ok' }
                'throws' { $outer | Should -Throw 'Purview portal request failed for Get.' }
                'reconnects the owner' { $outer | Should -Throw '*connection changed*' }
            }

            $script:purviewRequestFrames.Count | Should -Be 0
            $other = $script:frameIndependent
            [object]::ReferenceEquals($other.Headers, $script:frameRequests[0].Dictionary) | Should -BeTrue
            $null = Invoke-PurviewProxyRequest -WebSession $other -Path '/adtsch/AuditLogSearch' -Headers @{ 'x-ms-continuationtoken' = 'synthetic' }
            $script:frameRequests.Count | Should -Be 2
            $audit = $script:frameRequests[1]
            $audit.Wire['x-ms-continuationtoken'] | Should -Be 'synthetic'
            foreach ($name in 'tenantid', 'x-tid', 'x-only', 'x-xsrf-token', 'Authorization') {
                $audit.Wire.ContainsKey($name) | Should -BeFalse -Because "$name must not survive the outer request"
            }
            $audit.Agent | Should -Be 'baseline-agent'
            $audit.Wire['x-extra'] | Should -BeExactly 'upper,baseline'
            $other.Headers.Count | Should -Be 2
            $other.Headers['X-Extra'] | Should -BeExactly 'upper'
            $other.Headers['x-extra'] | Should -BeExactly 'baseline'
            $original['TenantId'] | Should -Be 'active'
            $original['X-Tid'] | Should -Be 'active'
            $original['Authorization'] | Should -Be 'Bearer synthetic-owner'
            if ($Outcome -eq 'reconnects the owner') {
                [object]::ReferenceEquals($owner.Headers, $script:frameOptions.Committed) | Should -BeTrue
                $owner.Headers['tenantid'] | Should -Be 'replacement'
                $owner.Headers['x-tid'] | Should -Be 'replacement'
                $owner.UserAgent | Should -Be 'replacement-agent'
            }
            else {
                [object]::ReferenceEquals($owner.Headers, $original) | Should -BeTrue
                $owner.UserAgent | Should -Be 'baseline-agent'
            }
        }
    }

    It 'restores the calling frame when a nested candidate validation fails' {
        InModuleScope PurviewInternals {
            $session = $script:frameIndependent
            $original = $session.Headers
            $script:frameCallback = {
                param($Session, $Index)
                if ($Index -eq 1) {
                    $outer = $Session.Headers
                    try { $null = Connect-PurviewPortal -WebSession $Session -TenantId candidate -ErrorAction Stop }
                    catch { $script:frameOptions.Failure = $_.Exception.Message }
                    $script:frameOptions.Restored = [object]::ReferenceEquals($outer, $Session.Headers)
                }
                else { throw 'synthetic validation failure' }
            }
            $null = Invoke-PurviewRestMethod -WebSession $session -Path '/api/outer' -Headers @{ 'x-extra' = 'once' }
            $script:frameOptions.Failure | Should -BeLike '*validation failed*'
            $script:frameOptions.Restored | Should -BeTrue
            $script:frameRequests[1].Wire['tenantid'] | Should -Be 'candidate'
            $script:frameRequests[1].Wire['x-extra'] | Should -Be 'baseline'
            [object]::ReferenceEquals($original, $session.Headers) | Should -BeTrue
            $script:purviewPortalConnection.TenantId | Should -Be 'active'
        }
    }

    It 'keeps priming headers out of the committed candidate session' {
        InModuleScope PurviewInternals {
            $session = $script:frameIndependent
            $session.Cookies.GetCookies('https://purview.microsoft.com/')['XSRF-TOKEN'].Expired = $true
            $session.Headers['Referer'] = 'https://fixture.invalid/original'
            $previous = $script:purviewPortalSession
            try { $null = Connect-PurviewPortal -WebSession $session -SkipValidation -TenantId candidate }
            finally { $previous.Dispose() }
            $script:frameRequests.Count | Should -Be 1
            $script:frameRequests[0].Wire['Referer'] | Should -Be 'https://purview.microsoft.com/'
            $session.Headers['Referer'] | Should -Be 'https://fixture.invalid/original'
            $session.Headers['tenantid'] | Should -Be 'candidate'
            $session.Headers['x-tid'] | Should -Be 'candidate'
        }
    }
}
