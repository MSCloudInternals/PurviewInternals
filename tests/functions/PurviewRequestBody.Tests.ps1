Describe 'Service and proxy request bodies at the web boundary' {
    BeforeEach {
        Mock Get-PurviewAccessToken -ModuleName PurviewInternals { @{ AccessToken = 'synthetic' } }
        Mock Get-PurviewAdaptiveScopePageHeader -ModuleName PurviewInternals { @{} }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers    = @{ 'Content-Type' = 'application/json' }
                Content    = '{"value":[]}'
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
        @{ Surface = 'Service'; Location = @{ Path = '/account/synthetic' } }
        @{ Surface = 'Proxy'; Location = @{ Uri = 'https://purview.microsoft.com/apiproxy/synthetic' } }
    ) {
        BeforeEach {
            $restParams = @{ Surface = $Surface; RawResponse = $true } + $Location
            if ($Surface -eq 'Proxy') {
                $restParams.WebSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            }
        }

        AfterEach {
            if ($restParams.WebSession) { $restParams.WebSession.Dispose() }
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

        It 'preserves raw byte, stream, and file inputs for Invoke-WebRequest' {
            $file = New-Item -Path (Join-Path $TestDrive 'payload.json') -ItemType File -Value '{}'
            $stream = [IO.MemoryStream]::new([byte[]]@(0x7b, 0x7d))
            try {
                foreach ($body in [byte[]]@(0x7b, 0x7d), $stream, $file) {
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
