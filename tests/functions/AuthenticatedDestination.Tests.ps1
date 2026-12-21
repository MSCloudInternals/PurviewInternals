Describe 'Purview Service destination' {
    InModuleScope PurviewInternals {
        BeforeEach {
            Mock Get-PurviewAccessToken { [pscustomobject]@{ AccessToken = 'synthetic' } }
            Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 302 } }
        }

        It 'rejects unsupported destinations before authentication or dispatch' {
            foreach ($target in @(
                'https://unrelated.invalid/path',
                'http://api.purview-service.microsoft.com/account',
                'https://api.purview-service.microsoft.com.invalid/account',
                'https://api.purview-service.microsoft.com:8443/account',
                'https://user@api.purview-service.microsoft.com/account',
                'https://api.purview-service.microsoft.com/account#fragment',
                '//unrelated.invalid/account',
                'http://127.0.0.1/body',
                'ftp://unrelated.invalid/account',
                'https:\unrelated.invalid'
            )) {
                { Invoke-PurviewServiceRequest -Uri $target } | Should -Throw '*Invalid Purview service destination*'
                { Invoke-PurviewServiceRequest -Path $target } | Should -Throw '*Invalid Purview service destination*'
            }
            { Invoke-PurviewServiceRequest -Uri '/account' } | Should -Throw '*Invalid Purview service destination*'
            { Invoke-PurviewServiceRequest -Path account -Headers @{ Host = 'unrelated.invalid' } } | Should -Throw '*Invalid Purview service destination*'
            Should -Invoke Get-PurviewAccessToken -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }

        It 'disables redirects for all supported forms and rejects raw redirect responses' {
            { Invoke-PurviewServiceRequest -Path account } | Should -Throw '*rejected a redirect*'
            { Invoke-PurviewServiceRequest -Path 'https://api.purview-service.microsoft.com/account' } | Should -Throw '*rejected a redirect*'
            { Invoke-PurviewServiceRequest -Uri 'https://API.purview-service.microsoft.com:443/account' -RawResponse } | Should -Throw '*rejected a redirect*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 3 -ParameterFilter {
                $PesterBoundParameters.ContainsKey('MaximumRedirection') -and $MaximumRedirection -eq 0
            }
        }
    }
}

Describe 'Graph paging for <Command>' -ForEach @(
    @{ Command = 'Get-PurviewAdministrativeUnit'; Collection = 'directory/administrativeUnits' }
    @{ Command = 'Get-PurviewFileQuarantineSite'; Collection = 'sites' }
) {
    It 'rejects invalid links before calling the authenticated proxy' {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Collection = $Collection } {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'AdministrativeUnit' }
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-WebRequest {}
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ value = @(); '@odata.nextLink' = $next }
            }

            Mock Invoke-PurviewProxyRequest {}
            foreach ($next in @(
                "https://unrelated.invalid/v1.0/${Collection}?page=2",
                "https://graph.microsoft.com.invalid/v1.0/${Collection}?page=2",
                "http://graph.microsoft.com/v1.0/${Collection}?page=2",
                "https://graph.microsoft.com:8443/v1.0/${Collection}?page=2",
                "https://user@graph.microsoft.com/v1.0/${Collection}?page=2",
                "https://graph.microsoft.com/v1.0/${Collection}?page=2#fragment",
                "https://purview.microsoft.com/apiproxy/other/v1.0/${Collection}?page=2",
                "https://graph.microsoft.com/v1.0/users?page=2",
                "//graph.microsoft.com/v1.0/${Collection}?page=2",
                [pscustomobject]@{ invalid = $true }
            )) {
                { & $Command } | Should -Throw '*Invalid Purview Graph continuation*'
            }
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'preserves opaque queries and stops a cycle across Graph and proxy aliases' {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Collection = $Collection } {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'AdministrativeUnit' }
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-WebRequest {}
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ value = @(); '@odata.nextLink' = $next }
            }

            $next = "https://graph.microsoft.com:443/v1.0/$Collection" + '?$skiptoken=A%2Bb%3D'
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{ value = @(); '@odata.nextLink' = $Uri }
            }
            { & $Command } | Should -Throw '*repeated a link*'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                $GraphContinuation -and $Uri -ceq ("https://purview.microsoft.com/apiproxy/msgraph/v1.0/$Collection" + '?$skiptoken=A%2Bb%3D')
            }
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'preserves a Graph query containing a DI path at the web boundary' {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Collection = $Collection } {
            $query = '?$skiptoken=A%2Bb/apiproxy/di/opaque%3D&$top=2'
            $expected = "https://purview.microsoft.com/apiproxy/msgraph/v1.0/$Collection$query"
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'AdministrativeUnit' }
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ value = @(); '@odata.nextLink' = "https://graph.microsoft.com/v1.0/$Collection$query" }
            }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Invoke-WebRequest {
                [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
            }

            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $null = & $Command -TenantId 'synthetic-tenant'
                Should -Invoke Invoke-WebRequest -Exactly -Times 1
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    $Uri.OriginalString -ceq $expected -and $Headers['x-tid'] -eq 'synthetic-tenant'
                }
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }
        }
    }

    It 'rejects redirects on an isolated continuation session without following them' {
        InModuleScope PurviewInternals -Parameters @{ Command = $Command; Collection = $Collection } {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'AdministrativeUnit' }
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-WebRequest {}
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ value = @(); '@odata.nextLink' = $next }
            }

            $next = "/apiproxy/msgraph/v1.0/${Collection}?page=2"
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.MaximumRedirection = 5
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Get-PurviewPortalContextHeaders { @{} }
            Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 307 } }
            { & $Command } | Should -Throw '*Graph continuation request failed*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $PesterBoundParameters.ContainsKey('MaximumRedirection') -and $MaximumRedirection -eq 0 -and
                $WebSession.MaximumRedirection -eq 0
            }
            $script:purviewPortalSession.MaximumRedirection | Should -Be 5
        }
    }

    It 'allows page 1000 and blocks the next distinct link' {
        InModuleScope PurviewInternals -Parameters @{ Collection = $Collection } {
            param($Collection)
            Mock Invoke-WebRequest {}
            $seen = [System.Collections.Generic.HashSet[string]]::new()
            1..998 | ForEach-Object { $null = $seen.Add([string]$_) }
            $link = "https://graph.microsoft.com/v1.0/${Collection}?page="
            $null = Resolve-PurviewGraphNextLink -NextLink ($link + '1000') -Collection $Collection -SeenLinks $seen
            { Resolve-PurviewGraphNextLink -NextLink ($link + '1001') -Collection $Collection -SeenLinks $seen } | Should -Throw '*page limit*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }
}
