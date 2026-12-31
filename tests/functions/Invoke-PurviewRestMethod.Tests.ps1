[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'stableServiceRoutes', Justification = 'Pester consumes the discovery variable as data for the Service route cases.')]
param()

Describe 'Invoke-PurviewRestMethod' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = $null
            $script:purviewPortalHeaders = $null
            $script:purviewPortalConnection = $null
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/html' }
                    Content    = '<html></html>'
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }
        }

        Set-PurviewConnectionSettings -SccAuth 'cookie-value' -TenantId '11111111-1111-1111-1111-111111111111' -SkipValidation | Out-Null
    }

    Context 'eDiscovery role mapping integrity' {
        BeforeEach {
            Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
            Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
            $role = '{"displayName":"Pilot","roleIdentifier":{"roleType":"RBACRole","name":"Review","roleId":"r1"},"roleGroups":[]}'
            $other = '{"displayName":"Other","roleIdentifier":{"roleType":"RBACRole","name":"Hold","roleId":"r2"},"roleGroups":[{"name":"Team","roleId":"g1"}]}'
            $http = @{ Code = 200; Json = "[$role,$other]" }
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                @{ StatusCode = $http.Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $http.Json }
            }
        }

        It 'preserves empty mappings, unassigned roles and group filtering' {
            $http.Json = '[]'
            @(Get-PurviewEDiscoveryRoleMapping).Count | Should -Be 0
            $http.Json = "[$role]"
            $single = Get-PurviewEDiscoveryRoleMapping
            $single.RoleGroupCount | Should -Be 0
            $single.RoleGroupIds.Count | Should -Be 0
            $http.Json = "[$role,$other]"
            (Get-PurviewEDiscoveryRoleMapping -Name 'Te*').RoleId | Should -Be 'r2'
        }

        It 'matches date-shaped group names without converting the original string' {
            $name = '2026-01-09T01:02:03Z'
            $http.Json = $http.Json.Replace('Team', $name)
            $result = Get-PurviewEDiscoveryRoleMapping -Name $name
            $result.RoleId | Should -Be 'r2'
            $result.RoleGroupNames[0] | Should -BeOfType [string]
            $result.RoleGroupNames[0] | Should -BeExactly $name
        }

        It 'counts only populated group records in sparse role mappings' {
            $http.Json = '[{"roleIdentifier":{"roleId":"r1"}},{"roleIdentifier":{"roleId":"r2"},"roleGroups":null},{"roleIdentifier":{"roleId":"r3"},"roleGroups":[null,{"roleId":"g1"}]}]'
            $rows = @(Get-PurviewEDiscoveryRoleMapping)
            $rows.RoleGroupCount | Should -Be @(0, 0, 1)
            $rows[2].RoleGroupIds | Should -Be @('g1')
        }

        It 'rejects <_> before filtering without partial output' -ForEach @(
            'partial', 'duplicate', 'envelope', 'null row', 'missing role ID', 'null role ID',
            'scalar groups', 'bad group', 'bad role', 'array identity', 'blank display name'
        ) {
            $failure = 'Invalid eDiscovery role mapping response.'
            switch ($_) {
                'partial' { $http.Code = 206; $failure = 'Purview apiproxy request failed for GET. HTTP 206.' }
                'duplicate' { $http.Json = $http.Json.Replace('"g1"', '"private-mapping","roleId":"g1"'); $failure = 'Purview apiproxy returned an invalid JSON response.' }
                'envelope' { $http.Json = '{"value":[]}' }
                'null row' { $http.Json = "[$role,null]"; $failure = "Invalid Purview response. Expected objects in 'role mappings'." }
                'missing role ID' { $http.Json = $http.Json.Replace('"roleId":"r2"', '"unknown":"r2"') }
                'null role ID' { $http.Json = $http.Json.Replace('"r2"', 'null') }
                'scalar groups' { $http.Json = $http.Json.Replace('[]', '{"name":"Team","roleId":"g1"}') }
                'bad group' { $http.Json = $http.Json.Replace('"g1"', 'null') }
                'bad role' { $http.Json = $http.Json.Replace('"Hold"', 'false') }
                'array identity' { $http.Json = $http.Json.Replace('"r2"', '["private-mapping"]') }
                'blank display name' { $http.Json = $http.Json.Replace('"Other"', '" "') }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewEDiscoveryRoleMapping -Name Pilot | ForEach-Object { $seen.Add($_) } } | Should -Throw $failure
            $seen.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-mapping'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
                $Uri -like '*/aedmcc/ediscovery/v1/getEDiscoveryRolesMapping*'
            }
        }
    }

    Context 'Alert policy inventory integrity' {
        BeforeEach {
            Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
            Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
            $http = @{ Code = 200 }
            $wire = @{
                ResultCode = 'Success'; LastPage = $true; RecordCount = 2; TotalResultCount = -1
                ResultData = @(@{ Name = 'Pilot'; Disabled = $false }, @{ Name = 'Other'; Disabled = $true })
            }
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                $json = ConvertTo-Json -InputObject $wire -Compress -Depth 6
                if ($http.Private) { $json = $json.Insert(1, '"private-alert-page":1,"private-alert-page":2,') }
                if ($http.Duplicate) { $json = $json.Replace('"LastPage":true', '"LastPage":false,"LastPage":true') }
                @{ StatusCode = $http.Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
            }
        }

        It 'rejects <_> before filtering and emits no partial policy list' -ForEach @(
            'HTTP partial', 'duplicate flag', 'private duplicate', 'continuation', 'last page false', 'record count',
            'populated 204', 'body partial', 'excluded row continuation', 'excluded row null flag'
        ) {
            $failure = 'Invalid or incomplete alert policy collection.'
            switch ($_) {
                'HTTP partial' { $http.Code = 206; $failure = 'Purview apiproxy request failed for GET. HTTP 206.' }
                'private duplicate' { $http.Private = $true; $failure = 'Purview apiproxy returned an invalid JSON response.' }
                'duplicate flag' { $http.Duplicate = $true; $failure = 'Purview apiproxy returned an invalid JSON response.' }
                'continuation' { $wire.ContinuationToken = 'private-alert-page' }
                'last page false' { $wire.LastPage = $false }
                'record count' { $wire.RecordCount = 1 }
                'populated 204' { $wire.ResultCode = 204 }
                'body partial' { $wire.ResultCode = 206 }
                'excluded row continuation' { $wire.ResultData[1].HasMore = $true }
                'excluded row null flag' { $wire.ResultData[1].LastPage = $null }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewAlertPolicy -Name Pilot -EnabledOnly | ForEach-Object { $seen.Add($_) } } | Should -Throw $failure
            $seen.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-alert-page'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
                $Uri -like '*/di/find/ProtectionAlert?*'
            }
        }

        It 'rejects <_> instead of manufacturing a blank policy' -ForEach @(
            'scalar ResultData', 'scalar value', 'metadata alone'
        ) {
            $wire.RecordCount = 1
            $wire.Remove('ResultData')
            switch ($_) {
                'scalar ResultData' { $wire.ResultData = 'private-alert-page' }
                'scalar value' { $wire.value = 42 }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewAlertPolicy -EnabledOnly | ForEach-Object { $seen.Add($_) } } | Should -Throw 'Invalid or incomplete alert policy collection.'
            $seen.Count | Should -Be 0
        }

        It 'accepts a singleton identified by Policy and omits null placeholders' {
            $wire.ResultData = @{ Policy = 'Pilot' }
            $wire.RecordCount = 1
            (Get-PurviewAlertPolicy -Name Pilot).Policy | Should -BeExactly Pilot
            $wire.ResultData = @($null, $wire.ResultData, $null)
            (Get-PurviewAlertPolicy -Name Pilot).Policy | Should -BeExactly Pilot
        }

        It 'checks the supplied count before applying local filters' {
            (Get-PurviewAlertPolicy -EnabledOnly).Name | Should -BeExactly Pilot
            $wire.ResultData = $null
            $wire.ResultCode = 204
            $wire.RecordCount = 0
            @(Get-PurviewAlertPolicy).Count | Should -Be 0
        }
    }

    It 'rejects duplicate retention <Field> before accepting an empty location inventory' -ForEach @(
        @{ Field = 'page flags'; Json = '{"LastPage":false,"LastPage":true,"ResultData":[]}' }
        @{ Field = 'private names'; Json = '{"priv-ret-244":1,"priv-ret-244":2,"ResultData":[]}' }
    ) {
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $Json
            }
        }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { throw 'Unexpected detail read' }
        $rows = [Collections.Generic.List[object]]::new()
        { Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Exchange |
                ForEach-Object { $rows.Add($_) } } | Should -Throw 'Purview apiproxy returned an invalid JSON response.'
        $rows.Count | Should -Be 0
        ($global:Error | Out-String) | Should -Not -Match 'priv-ret-244'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            ([uri]$Uri).AbsolutePath -eq '/apiproxy/di/find/RetentionCompliancePolicy'
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects duplicate <Field> before returning <View> policy results' -ForEach @(
        @{ View = 'DLP status'; Field = 'LastPage'; Policy = 'DlpCompliancePolicy'; Options = @{ Status = $true } }
        @{ View = 'DLP diagnostics'; Field = 'FailedLocations'; Policy = 'DlpCompliancePolicy'; Options = @{ WithDiagnostics = $true } }
        @{ View = 'auto-label status'; Field = 'ItemsMatchedDuringTestMode'; Policy = 'AutoSensitivityLabelPolicy'; Options = @{ Status = $true } }
    ) {
        $row = '{"Name":"private-policy-marker","Guid":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"'
        $json = if ($Field -eq 'LastPage') {
            '{"LastPage":false,"LastPage":true,"ResultData":[' + $row + '}]}'
        }
        else {
            '{"ResultData":[' + $row + ',"' + $Field + '":3,"' + $Field + '":0}]}'
        }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
        }
        $rows = [Collections.Generic.List[object]]::new()
        { & "Get-Purview$Policy" @Options | ForEach-Object { $rows.Add($_) } } | Should -Throw 'Unable to retrieve * policy status.'
        $rows.Count | Should -Be 0
        ($global:Error | Out-String) | Should -Not -Match 'private-policy-marker'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            ([uri]$Uri).AbsolutePath -eq "/apiproxy/di/find/$Policy"
        }
    }

    It 'rejects <Shape> before projecting eDiscovery cases' -ForEach @(
        @{ Shape = 'HTTP partial content'; Code = 206; FixtureJson = '{"value":[{"id":"synthetic"}]}' }
        @{ Shape = 'duplicate continuation metadata'; Code = 200; FixtureJson = '{"@odata.nextLink":"private-case-link","@odata.nextLink":null,"value":[]}' }
    ) {
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{ StatusCode = $Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $FixtureJson }
        }
        { Get-PurviewEDiscoveryCase } | Should -Throw -ErrorId 'PurviewEDiscoveryCaseUnavailable*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            ([uri]$Uri).AbsolutePath -eq "/apiproxy/aedmcc/ediscovery/v1/purviewcases"
        }
    }

    It 'rejects <Shape> before counting DLP alerts' -ForEach @(
        @{ Shape = 'HTTP partial content'; Code = 206; FixtureJson = '{"ResultData":[{"Policies":[]}]}' }
        @{ Shape = 'duplicate continuation metadata'; Code = 200; FixtureJson = '{"LastPage":false,"LastPage":true,"ResultData":[]}' }
    ) {
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{ StatusCode = $Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $FixtureJson }
        }
        { Get-PurviewDlpAlertInsight } | Should -Throw -ErrorId 'PurviewDlpAlertInsightUnavailable*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            ([uri]$Uri).AbsolutePath -eq "/apiproxy/di/find/DlpAlertAgentPolicyInsights"
        }
    }

    It 'preserves date-shaped case names only on decoded proxy paths' {
        $content = '{"value":[{"displayName":"2026-01-09T01:02:03Z","createdDateTime":"2026-01-09T01:02:03Z"}]}'
        Mock Update-PurviewConnectionSettings {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        }
        $path = '/aedmcc/ediscovery/v1/purviewcases'
        InModuleScope PurviewInternals -Parameters @{ CasePath = $path } {
            param($CasePath)
            $default = Invoke-PurviewProxyRequest -Path $CasePath
            $default.value[0].displayName | Should -BeOfType [datetime]
            $selected = Invoke-PurviewProxyRequest -Path '/synthetic' -PreserveJsonNames
            $selected.value[0].displayName | Should -BeExactly '2026-01-09T01:02:03Z'
        }

        $direct = Invoke-PurviewRestMethod -Surface Proxy -Path $path
        $direct.value[0].displayName | Should -BeExactly '2026-01-09T01:02:03Z'
        $direct.value[0].createdDateTime | Should -BeOfType [datetime]
        $byUri = Invoke-PurviewRestMethod -Surface Proxy -Uri "https://purview.microsoft.com/apiproxy$path"
        $byUri.value[0].displayName | Should -BeOfType [datetime]
        (Invoke-PurviewRestMethod -Path $path -RawResponse).Content | Should -BeExactly $content
    }

    It 'routes same-origin paths to the portal dispatcher' {
        InModuleScope PurviewInternals {
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'text/plain' }
                    Content    = ''
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' }

            $response = Invoke-PurviewRestMethod -Path '/api/Auth/getSpaAuthCode'
            $response | Should -Be ''
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/api/Auth/getSpaAuthCode' }
        }
    }

    It 'injects tenantid for DI proxy requests' {
        InModuleScope PurviewInternals {
            Mock Update-PurviewConnectionSettings { $script:purviewPortalConnection }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers    = @{ 'Content-Type' = 'application/json' }
                    Content    = '{"value":[]}'
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliancePolicy?tenantid=11111111-1111-1111-1111-111111111111' -and
                $Headers['tenantid'] -eq '11111111-1111-1111-1111-111111111111'
            }

            $response = Invoke-PurviewRestMethod -Path '/di/find/DlpCompliancePolicy' -Surface Proxy
            @($response.value).Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliancePolicy?tenantid=11111111-1111-1111-1111-111111111111'
            }
        }
    }

    It 'routes catalog service paths to the service dispatcher before the generic portal api heuristic' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    entityDefs = @()
                }
            } -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            }

            $response = Invoke-PurviewRestMethod -Path '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            @($response.entityDefs).Count | Should -Be 0
            Should -Invoke Invoke-PurviewServiceRequest -Times 1 -Exactly -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03'
            }
        }
    }
}

Describe 'Invoke-PurviewRestMethod surface selection' {
    BeforeDiscovery {
        $stableServiceRoutes = @(
            Get-PurviewDiscoveryRoute -Surface Service -StableOnly |
                Where-Object { $_.path.StartsWith('/') } |
                ForEach-Object { @{ Name = $_.name; Path = $_.path; Method = $_.method } }
        )
    }

    BeforeEach {
        Mock Invoke-PurviewServiceRequest { 'Service' } -ModuleName PurviewInternals
        Mock Invoke-PurviewProxyRequest { 'Proxy' } -ModuleName PurviewInternals
        Mock Invoke-PurviewPortalRequest { 'Portal' } -ModuleName PurviewInternals
    }

    It 'routes stable registered Service path <Name> to Service in Auto' -ForEach $stableServiceRoutes {
        $expectedPath = $Path
        $expectedMethod = $Method
        Invoke-PurviewRestMethod -Path $expectedPath -Method $expectedMethod -Surface Auto | Should -Be 'Service'
        Should -Invoke Invoke-PurviewServiceRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Path -eq $expectedPath -and $Method -eq $expectedMethod
        }
    }

    It 'selects the registered dispatcher for every stable path' {
        foreach ($route in Get-PurviewDiscoveryRoute -StableOnly) {
            Invoke-PurviewRestMethod -Path $route.Path | Should -Be $route.Surface -Because $route.Name
        }
    }

    It 'routes <Path> with <Surface> to <Dispatcher>' -TestCases @(
        @{ Path = '/share/receivedShares/detached'; Surface = 'Auto'; Dispatcher = 'Service' }
        @{ Path = '/share/receivedShares'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detachedOther'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached/other'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/other'; Surface = 'Auto'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached'; Surface = 'Proxy'; Dispatcher = 'Proxy' }
        @{ Path = '/share/receivedShares/detached'; Surface = 'Portal'; Dispatcher = 'Portal' }
        @{ Path = '/share/other'; Surface = 'Service'; Dispatcher = 'Service' }
    ) {
        Invoke-PurviewRestMethod -Path $Path -Surface $Surface | Should -Be $Dispatcher
    }

    It 'selects Service for an absolute Path with explicit HTTPS port before the portal heuristic' {
        $target = 'https://api.purview-service.microsoft.com:443/catalog/api/search/query'
        Invoke-PurviewRestMethod -Path $target | Should -Be 'Service'
        Should -Invoke Invoke-PurviewServiceRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Path -ceq $target
        }
        Should -Invoke Invoke-PurviewPortalRequest -ModuleName PurviewInternals -Exactly -Times 0
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'routes absolute URI <Uri> to <Dispatcher> in Auto' -TestCases @(
        @{ Uri = 'https://API.purview-service.microsoft.com:443/account'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com:443?name=test'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com'; Dispatcher = 'Service' }
        @{ Uri = 'https://api.purview-service.microsoft.com/share/receivedShares/detached'; Dispatcher = 'Service' }
        @{ Uri = 'https://purview.microsoft.com/share/receivedShares/detached'; Dispatcher = 'Proxy' }
        @{ Uri = 'https://purview.microsoft.com/api/Auth/getSpaAuthCode'; Dispatcher = 'Portal' }
    ) {
        Invoke-PurviewRestMethod -Uri $Uri -Surface Auto | Should -Be $Dispatcher
    }
}

Describe 'Session-bound Portal and Proxy tenant routing' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:independentSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:independentSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'own%2Bcookie', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'ambient'; ClientVersion = 'active-version' }
            $script:purviewPortalHeaders = @{ tenantid = 'ambient'; 'x-tid' = 'ambient'; 'x-clientpage' = 'active-page' }
            Mock Test-PurviewConnectionRefreshRequired { $false }
            Mock Invoke-WebRequest { [pscustomobject]@{ Uri = $Uri; Headers = $Headers; Session = $WebSession; Body = $Body } }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:independentSession.Dispose()
            $script:independentSession = $script:purviewPortalSession = $script:purviewPortalConnection = $script:purviewPortalHeaders = $null
        }
    }

    It 'uses only the independent session for <Path>' -ForEach @(
        @{ Path = '/api/example' }
        @{ Path = '/di/find/example' }
        @{ Path = '/other/example' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Path = $Path } {
            $result = Invoke-PurviewRestMethod -Path $Path -WebSession $script:independentSession -RawResponse
            [object]::ReferenceEquals($result.Session, $script:independentSession) | Should -BeTrue
            $result.Uri.Query | Should -BeNullOrEmpty
            $result.Headers.ContainsKey('tenantid') | Should -BeFalse
            $result.Headers.ContainsKey('x-tid') | Should -BeFalse
            $result.Headers['x-clientpage'] | Should -Not -Be 'active-page'
            if ($Path -eq '/api/example') { $result.Headers['x-xsrf-token'] | Should -BeExactly 'own+cookie' }
            Should -Invoke Test-PurviewConnectionRefreshRequired -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 1
        }
    }

    It 'retains active defaults for an explicitly passed active session on <Path>' -ForEach @(
        @{ Path = '/api/example'; Query = '' }
        @{ Path = '/di/find/example'; Query = '?tenantid=ambient' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Path = $Path; Query = $Query } {
            $result = Invoke-PurviewRestMethod -Path $Path -WebSession $script:purviewPortalSession -RawResponse
            $result.Uri.Query | Should -BeExactly $Query
            $result.Headers.tenantid | Should -Be 'ambient'
            $result.Headers['x-tid'] | Should -Be 'ambient'
            $result.Headers['x-clientpage'] | Should -Be 'active-page'
            Should -Invoke Test-PurviewConnectionRefreshRequired -Exactly -Times 1
        }
    }

    It 'applies the supplied selector before caller overrides on <Target>' -ForEach @(
        @{ Target = 'https://purview.microsoft.com/api/example'; Query = '' }
        @{ Target = 'https://purview.microsoft.com/apiproxy/di/find/example?limit=1'; Query = '?limit=1&tenantid=own%2Btid' }
        @{ Target = 'https://purview.microsoft.com/apiproxy/di/find/example?tenantId=own%2Btid'; Query = '?tenantId=own%2Btid' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Target = $Target; Query = $Query } {
            $result = Invoke-PurviewRestMethod -Uri $Target -WebSession $script:independentSession -RawResponse -TenantId 'own+tid' -Method Post -Body @{ example = 1 } -Headers @{ 'X-Tid' = 'caller' }
            $result.Headers.tenantid | Should -BeExactly 'own+tid'
            $result.Headers['x-tid'] | Should -BeExactly 'caller'
            $result.Uri.Query | Should -BeExactly $Query
            $result.Body | Should -BeExactly '{"example":1}'
            $script:purviewPortalHeaders.tenantid | Should -Be 'ambient'
        }
    }

    It 'rejects <Path> before refresh or dispatch' -ForEach @(
        @{ Path = '/api/example?tenantid=other' }
        @{ Path = '/di/find/example?%74enantId=other' }
        @{ Path = '/di/find/example?tenantid=own&TenantId=other' }
        @{ Path = '/di/find/example?tenantid=' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Path = $Path } {
            { Invoke-PurviewRestMethod -Path $Path -WebSession $script:purviewPortalSession -TenantId own } | Should -Throw '*tenant query*'
            Should -Invoke Test-PurviewConnectionRefreshRequired -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'requires a selector for independent registered tenant placeholders' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { throw 'Unexpected ambient lookup' }
            { Invoke-PurviewRegisteredRoute -Name GetPurviewForAISetting -WebSession $script:independentSession } | Should -Throw '*requires a tenant ID*'
            Should -Invoke Get-PurviewConnection -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'forwards an independent registered selector for <Name>' -ForEach @(
        @{ Name = 'GetPurviewForAISetting' }
        @{ Name = 'GetCachedRoles' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Name = $Name } {
            $result = Invoke-PurviewRegisteredRoute -Name $Name -WebSession $script:independentSession -TenantId own -RawResponse -AllowUnstable
            $result.Headers.tenantid | Should -Be 'own'
            $result.Headers['x-tid'] | Should -Be 'own'
            if ($Name -eq 'GetPurviewForAISetting') { $result.Uri.Query | Should -BeExactly '?tenantid=own' }
        }
    }

    It 'keeps a decoded query selector consistent with both default headers' {
        InModuleScope PurviewInternals {
            $result = Invoke-PurviewRestMethod -Path '/di/example?tenantId=own%2Btid' -WebSession $script:independentSession -RawResponse
            $result.Headers.tenantid | Should -BeExactly 'own+tid'
            $result.Headers['x-tid'] | Should -BeExactly 'own+tid'
            $result.Uri.Query | Should -BeExactly '?tenantId=own%2Btid'
        }
    }

    It 'rejects conflicting registered path selectors before dispatch' {
        InModuleScope PurviewInternals {
            $params = @{ Name = 'GetPurviewInsiderRiskMcasEnabled'; WebSession = $script:independentSession; TenantId = 'own' }
            { Invoke-PurviewRegisteredRoute @params -PlaceholderValues @{ TenantId = 'other' } } | Should -Throw '*conflicting tenant placeholder*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'rejects a registered Service session before token acquisition' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAccessToken { throw 'Unexpected token acquisition' }
            { Invoke-PurviewRegisteredRoute -Name GetPurviewAccountDetail -WebSession $script:independentSession } | Should -Throw '*WebSession*'
            Should -Invoke Get-PurviewAccessToken -Exactly -Times 0
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }

    It 'preserves the Service routing override without changing token acquisition' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAccessToken { @{ AccessToken = 'synthetic' } }
            $result = Invoke-PurviewRestMethod -Path '/account' -TenantId own -RawResponse
            $result.Headers['x-tid'] | Should -Be 'own'
            $result.Headers.Authorization | Should -Be 'Bearer synthetic'
            $result.Session | Should -BeNullOrEmpty
            Should -Invoke Get-PurviewAccessToken -Exactly -Times 1 -ParameterFilter {
                $Resource -eq 'https://api.purview-service.microsoft.com/' -and -not $PesterBoundParameters.ContainsKey('TenantId')
            }
        }
    }

    It 'keeps tenant selectors out of independent page headers and referers' {
        InModuleScope PurviewInternals {
            $headers = Get-PurviewPageHeader -Page 'Audit' -WebSession $script:independentSession
            $headers.Referer | Should -BeExactly 'https://purview.microsoft.com/audit/auditsearch'
            $headers.ContainsKey('x-tid') | Should -BeFalse
            $headers = Get-PurviewPageHeader -Page 'Audit' -WebSession $script:independentSession -TenantId own
            $headers.Referer | Should -BeExactly 'https://purview.microsoft.com/audit/auditsearch?tid=own'
            $headers['x-tid'] | Should -Be 'own'
        }
    }

    It 'requires a tenant for the independent Admin proxy path' {
        InModuleScope PurviewInternals {
            $params = @{ CmdletName = 'Get-PolicyConfig'; RefererPath = '/'; ClientPage = 'example'; WebSession = $script:independentSession }
            { Invoke-PurviewAdminApiCommand @params } | Should -Throw '*No Purview tenant ID*'
            Should -Invoke Invoke-WebRequest -Exactly -Times 0
        }
    }
}
