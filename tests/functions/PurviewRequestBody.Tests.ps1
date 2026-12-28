Describe 'Portal, Service, and Proxy request bodies at the web boundary' {
    BeforeEach {
        Mock Get-PurviewAccessToken -ModuleName PurviewInternals { @{ AccessToken = 'synthetic' } }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'AdaptiveScope' }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers    = @{ 'Content-Type' = 'application/json' }
                Content    = switch ($Uri.AbsolutePath) {
                    '/account/features' { '{"features":{}}' }
                    '/api/gateway/actions/collections/me' { '{}' }
                    default { '{"value":[]}' }
                }
                Request    = $PesterBoundParameters
            }
        }
    }

    It 'serializes the nested Catalog <Command> filter and facets' -ForEach @(
        @{ Command = 'Get-PurviewCatalogOverview'; Parameters = @{} }
        @{ Command = 'Search-PurviewCatalog'; Parameters = @{ Keyword = 'synthetic' } }
    ) {
        & $Command @Parameters | Out-Null

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Body -isnot [string] -or $ContentType -ne 'application/json') { return $false }
            $json = ConvertFrom-Json -InputObject $Body -AsHashtable
            (
                $Method -eq 'Post' -and $Uri.AbsolutePath -eq '/catalog/api/search/query' -and
                $json.filter.and[0].not.or[0].attributeName -eq 'size' -and
                $json.facets -is [array] -and $json.facets.Count -gt 0
            )
        }
    }

    It 'preserves the account feature name array for <Case>' -ForEach @(
        @{ Case = 'one explicit name'; Parameters = @{ Name = @('first') }; Wire = '{"features":["first"]}' }
        @{ Case = 'two explicit names'; Parameters = @{ Name = @('first', 'second') }; Wire = '{"features":["first","second"]}' }
        @{ Case = 'empty input'; Parameters = @{ Name = @() }; Wire = $null }
    ) {
        Get-PurviewAccountFeature @Parameters | Out-Null

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Uri.AbsolutePath -ne '/account/features' -or $Body -isnot [string]) { return $false }
            if ($null -ne $Wire) { return $Body -ceq $Wire }
            $features = (ConvertFrom-Json -InputObject $Body).features
            return $features -is [array] -and $features.Count -gt 0
        }
    }

    It 'preserves the account permission action array for <Case>' -ForEach @(
        @{ Case = 'one explicit action'; Parameters = @{ Action = @('first') }; Wire = '["first"]' }
        @{ Case = 'two explicit actions'; Parameters = @{ Action = @('first', 'second') }; Wire = '["first","second"]' }
        @{ Case = 'empty input'; Parameters = @{ Action = @() }; Wire = $null }
    ) {
        Get-PurviewAccountPermission @Parameters | Out-Null

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Uri.AbsolutePath -ne '/api/gateway/actions/collections/me' -or $Body -isnot [string]) { return $false }
            if ($null -ne $Wire) { return $Body -ceq $Wire }
            $actions = ConvertFrom-Json -InputObject $Body -NoEnumerate
            return $actions -is [array] -and $actions.Count -gt 0
        }
    }

    It 'serializes a single collection ID as a top-level array' {
        Get-PurviewCollectionPermission | Out-Null

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            (
                $Uri.AbsolutePath -eq '/api/gateway/collections/actions/me' -and
                $Body -is [string] -and $Body -ceq '["root"]'
            )
        }
    }

    It 'serializes adaptive scope permission with an empty nested array' {
        InModuleScope PurviewInternals {
            $originalSession = $script:purviewPortalSession
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $script:purviewPortalSession = $session
                Test-PurviewAdaptiveScopePermission | Out-Null
            }
            finally {
                $script:purviewPortalSession = $originalSession
                $session.Dispose()
            }
        }

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            if ($Body -isnot [string] -or $ContentType -ne 'application/json') { return $false }
            $permission = (ConvertFrom-Json -InputObject $Body).ScopePermissionInfo
            (
                $Uri.AbsolutePath -eq '/apiproxy/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes' -and
                $permission.Permission -eq 'microsoft.compliance/AdaptiveScope/Get' -and
                $permission.PermissionParameters -is [array] -and $permission.PermissionParameters.Count -eq 0
            )
        }
    }

    Context 'Public REST on <Surface>' -ForEach @(
        @{ Surface = 'Portal'; Location = @{ Path = '/api/synthetic' } }
        @{ Surface = 'Service'; Location = @{ Path = '/account/synthetic' } }
        @{ Surface = 'Proxy'; Location = @{ Uri = 'https://purview.microsoft.com/apiproxy/synthetic' } }
    ) {
        BeforeEach {
            $restParams = @{ Surface = $Surface; RawResponse = $true } + $Location
            if ($Surface -in 'Portal', 'Proxy') {
                $restParams.WebSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            }
        }

        AfterEach {
            if ($restParams.WebSession) { $restParams.WebSession.Dispose() }
        }

        It 'rejects a deep body before dispatch instead of serializing a type name' {
            $payload = @{ name = 'leaf' }
            1..22 | ForEach-Object { $payload = @{ next = $payload } }
            { Invoke-PurviewRestMethod @restParams -Method Post -Body $payload } | Should -Throw
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly -ModuleName PurviewInternals
        }

        It 'defaults a supplied single-item body to a JSON array' {
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body @('root')).Request
            $request.ContentType | Should -Be 'application/json'
            $request.Body | Should -BeExactly '["root"]'
        }

        It 'omits Body and ContentType from a bodyless GET' {
            $request = (Invoke-PurviewRestMethod @restParams).Request
            $request.ContainsKey('Body') | Should -BeFalse
            $request.ContainsKey('ContentType') | Should -BeFalse
        }

        It 'serializes vendor JSON types with parameters' {
            $type = 'application/vnd.synthetic+json; charset=utf-8'
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body @{ items = @() } -ContentType $type).Request
            $request.ContentType | Should -BeExactly $type
            $request.Body | Should -BeExactly '{"items":[]}'
        }

        It 'honors a non-JSON Content-Type supplied in Headers' {
            $form = @{ name = 'synthetic' }
            $headers = @{ 'Content-Type' = 'application/x-www-form-urlencoded' }
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $form -Headers $headers).Request
            $request.ContainsKey('ContentType') | Should -BeFalse
            [object]::ReferenceEquals($request.Body, $form) | Should -BeTrue
        }

        It 'preserves a pre-serialized JSON string verbatim' {
            $json = ' [ "root" ] '
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $json -ContentType application/json).Request
            $request.Body | Should -BeExactly $json
        }

        It 'passes an explicit form body through as the original object' {
            $form = @{ name = 'synthetic' }
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $form -ContentType application/x-www-form-urlencoded).Request
            [object]::ReferenceEquals($request.Body, $form) | Should -BeTrue
        }

        It 'passes an escaped file path and explicit content type to the web cmdlet' {
            $filePath = Join-Path $TestDrive 'fixture[1].bin'
            [System.IO.File]::WriteAllBytes($filePath, [byte[]]@(0, 128, 255))
            $file = Get-Item -LiteralPath $filePath
            $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $file -ContentType 'application/octet-stream').Request
            $request.InFile | Should -BeExactly ([WildcardPattern]::Escape($file.FullName))
            $request.ContentType | Should -BeExactly 'application/octet-stream'
            $request.ContainsKey('Body') | Should -BeFalse
        }

        It 'preserves raw byte and stream inputs for Invoke-WebRequest' {
            $stream = [IO.MemoryStream]::new([byte[]]@(0x7b, 0x7d))
            try {
                foreach ($body in [byte[]]@(0x7b, 0x7d), $stream) {
                    $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $body -ContentType application/json).Request
                    [object]::ReferenceEquals($request.Body, $body) | Should -BeTrue

                    $request = (Invoke-PurviewRestMethod @restParams -Method Post -Body $body).Request
                    $request.ContainsKey('ContentType') | Should -BeFalse
                    [object]::ReferenceEquals($request.Body, $body) | Should -BeTrue
                }
            }
            finally {
                $stream.Dispose()
            }
        }
    }
}

Describe 'Portal and Proxy request bodies on localhost' {
    It 'sends the expected bytes and content type for <Case>' -ForEach @(
        @{ Case = 'proxy FileInfo'; Surface = 'Proxy'; FileBody = $true; ExpectedType = 'application/octet-stream' }
        @{
            Case         = 'explicit Portal JSON'
            Surface      = 'Portal'
            ExplicitType = 'application/json'
            ExpectedType = 'application/json'
            ExpectedBody = '{"name":"a b+c"}'
        }
        @{
            Case         = 'inherited proxy form'
            Surface      = 'Proxy'
            SessionType  = 'application/x-www-form-urlencoded'
            ExpectedType = 'application/x-www-form-urlencoded'
            ExpectedBody = 'name=a+b%2Bc'
        }
        @{
            Case         = 'inherited proxy vendor JSON'
            Surface      = 'Proxy'
            SessionType  = 'application/vnd.synthetic+json'
            ExpectedType = 'application/vnd.synthetic+json'
            ExpectedBody = '{"name":"a b+c"}'
        }
        @{
            Case         = 'request header overriding the proxy session'
            Surface      = 'Proxy'
            SessionType  = 'application/json'
            HeaderType   = 'application/x-www-form-urlencoded'
            ExpectedType = 'application/x-www-form-urlencoded'
            ExpectedBody = 'name=a+b%2Bc'
        }
        @{
            Case         = 'explicit content type overriding both headers'
            Surface      = 'Proxy'
            SessionType  = 'application/x-www-form-urlencoded'
            HeaderType   = 'text/plain'
            ExplicitType = 'application/json'
            ExpectedType = 'application/json'
            ExpectedBody = '{"name":"a b+c"}'
        }
    ) {
        $parameters = @{ Surface = $Surface; Method = 'Post' }
        if ($FileBody) {
            $filePath = Join-Path $TestDrive 'fixture[1].bin'
            $expectedBytes = [byte[]]@(0x00, 0x0a, 0x0d, 0x80, 0xff)
            [System.IO.File]::WriteAllBytes($filePath, $expectedBytes)
            $parameters.Body = Get-Item -LiteralPath $filePath
            $parameters.ContentType = $ExpectedType
        }
        else {
            $expectedBytes = [System.Text.Encoding]::ASCII.GetBytes($ExpectedBody)
            $parameters.Body = @{ name = 'a b+c' }
            if ($HeaderType) { $parameters.Headers = @{ 'Content-Type' = $HeaderType } }
            if ($ExplicitType) { $parameters.ContentType = $ExplicitType }
        }

        $invoke = {
            param($Manifest, $Parameters, $SessionType)

            $ErrorActionPreference = 'Stop'
            $module = Import-Module $Manifest -PassThru
            & $module {
                param($Parameters, $SessionType)

                $session = $null
                try {
                    if ($Parameters.Surface -in 'Portal', 'Proxy') {
                        $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                        if ($SessionType) { $session.Headers['Content-Type'] = $SessionType }
                        $Parameters.WebSession = $session
                    }
                    Invoke-PurviewRestMethod @Parameters | Out-Null
                }
                finally {
                    if ($session) { $session.Dispose() }
                }
            } $Parameters $SessionType
        }

        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $runner = [powershell]::Create()
        $client = $null
        $reader = $null
        try {
            $listener.Start()
            $parameters.Uri = 'http://127.0.0.1:{0}/body' -f $listener.LocalEndpoint.Port
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($invoke.ToString()).AddArgument($manifest).AddArgument($parameters).AddArgument($SessionType)
            $operation = $runner.BeginInvoke()
            $client = $listener.AcceptTcpClientAsync().WaitAsync([timespan]::FromSeconds(8)).GetAwaiter().GetResult()
            $stream = $client.GetStream()
            $stream.ReadTimeout = 5000
            # Latin-1 maps each byte to one character so the reader can share its buffer with the body.
            $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::Latin1)
            $reader.ReadLine() | Should -BeExactly 'POST /body HTTP/1.1'
            $headers = @{}
            while ($line = $reader.ReadLine()) {
                $name, $value = $line -split ':', 2
                $headers[$name] = $value.Trim()
            }

            $length = [int]$headers['Content-Length']
            $length | Should -BeGreaterThan 0
            $length | Should -BeLessThan 2048
            $body = [char[]]::new($length)
            $reader.ReadBlock($body, 0, $length) | Should -Be $length

            $response = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: 2`r`nConnection: close`r`n`r`n{}")
            $stream.Write($response, 0, $response.Length)
            $operation.AsyncWaitHandle.WaitOne([timespan]::FromSeconds(8)) | Should -BeTrue
            $null = $runner.EndInvoke($operation)

            $headers['Content-Type'] | Should -BeExactly $ExpectedType
            [Convert]::ToHexString([System.Text.Encoding]::Latin1.GetBytes($body)) |
                Should -BeExactly ([Convert]::ToHexString($expectedBytes))
        }
        finally {
            if ($reader) { $reader.Dispose() }
            if ($client) { $client.Dispose() }
            $listener.Stop()
            $runner.Dispose()
        }
    }
}
