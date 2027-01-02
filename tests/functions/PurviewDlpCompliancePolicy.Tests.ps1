[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'createsAndUpdates', Justification = 'Pester consumes the discovery variable as data for several It blocks.')]
param()

Describe 'DLP compliance policy and rule commands' {
    BeforeDiscovery {
        $operations = @(
            @{
                Verb = 'New'; Kind = 'Policy'
                Options = @{ Name = 'Devices Pilot'; EndpointDlpLocation = @('All'); ExchangeLocationException = @('Excluded'); Priority = 0 }
                Expected = @{ Name = 'Devices Pilot'; Mode = 'Enable'; EndpointDlpLocation = @('All'); ExchangeLocationException = @('Excluded'); Priority = 0 }
            }
            @{
                Verb = 'Set'; Kind = 'Policy'
                Options = @{ Name = 'Devices Pilot'; Mode = 'TestWithNotifications'; AddEndpointDlpLocation = @('All'); RemoveExchangeLocation = @('Excluded'); Comment = '' }
                Expected = @{ Identity = 'Devices Pilot'; Mode = 'TestWithNotifications'; AddEndpointDlpLocation = @('All'); RemoveExchangeLocation = @('Excluded'); Comment = '' }
            }
            @{
                Verb = 'Remove'; Kind = 'Policy'
                Options = @{ PolicyId = 'Devices Pilot' }
                Expected = @{ Identity = 'Devices Pilot' }
            }
            @{
                Verb = 'New'; Kind = 'Rule'
                Options = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot'; AdvancedRule = @(@{ Condition = 'synthetic' }); Disabled = $false }
                Expected = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot'; AdvancedRule = '[{"Condition":"synthetic"}]'; Disabled = $false }
            }
            @{
                Verb = 'Set'; Kind = 'Rule'
                Options = @{ RuleId = 'Pilot Rule'; AdvancedRule = ' { "Condition": "synthetic" } '; BlockAccess = $true; ReportSeverityLevel = 'Low' }
                Expected = @{ Identity = 'Pilot Rule'; AdvancedRule = ' { "Condition": "synthetic" } '; BlockAccess = $true; ReportSeverityLevel = 'Low' }
            }
            @{
                Verb = 'Remove'; Kind = 'Rule'
                Options = @{ Guid = 'Pilot Rule' }
                Expected = @{ Identity = 'Pilot Rule' }
            }
        )
        $createsAndUpdates = $operations | Where-Object Verb -ne Remove
    }

    BeforeEach {
        InModuleScope PurviewInternals {
            $script:dlpTestConnection = @{
                Session = $script:purviewPortalSession
                Connection = $script:purviewPortalConnection
                Headers = $script:purviewPortalHeaders
                Epoch = $script:purviewDisconnectEpoch
                Revision = $script:purviewConnectionRevision
            }
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'synthetic-default-tenant' }
            $script:purviewPortalHeaders = @{}
            $script:purviewDisconnectEpoch = [object]::new()
            $script:purviewConnectionRevision = [object]::new()
        }
        Mock Test-PurviewConnectionRefreshRequired { $false } -ModuleName PurviewInternals
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest { throw 'Unexpected offline web request.' } -ModuleName PurviewInternals
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:dlpTestConnection.Session
            $script:purviewPortalConnection = $script:dlpTestConnection.Connection
            $script:purviewPortalHeaders = $script:dlpTestConnection.Headers
            $script:purviewDisconnectEpoch = $script:dlpTestConnection.Epoch
            $script:purviewConnectionRevision = $script:dlpTestConnection.Revision
            Remove-Variable dlpTestConnection -Scope Script
        }
    }

    It 'serializes the scoped Ucc read and correlates a DataInsights response' {
        Mock Invoke-WebRequest {
            $content = if ($Method -eq 'Post' -and $Uri -like '*/InvokeCommand') {
                '{"value":[{"Guid":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Policy":"55555555-5555-5555-5555-555555555555"}]}'
            }
            else {
                '{"ResultData":[{"Name":"Pilot","Guid":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals
        (Get-PurviewDlpComplianceRule -ScopedPolicyGuid '55555555-5555-5555-5555-555555555555').Name | Should -Be Pilot
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'Post' -and $Headers['x-servicetype'] -eq 'Ucc' -and
            $Body -cmatch '"policy"\s*:\s*"55555555-5555-5555-5555-555555555555"'
        }
    }

    Context 'Scoped rule HTTP responses' {
        BeforeEach {
            $policy = '55555555-5555-5555-5555-555555555555'
            $timestamp = '2026-12-29T01:02:03.4500000+02:00'
            $status = @{ Admin = 200; Inventory = 200 }
            Mock Invoke-WebRequest {
                if ($Uri -like '*/InvokeCommand') {
                    $code = $status.Admin
                    $content = '{"value":[{"Guid":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","Policy":"55555555-5555-5555-5555-555555555555"}]}'
                }
                else {
                    $code = $status.Inventory
                    $content = '{"ResultData":[{"Name":"2026-12-29T01:02:03.4500000+02:00","Guid":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"}]}'
                }
                @{ StatusCode = $code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
            } -ModuleName PurviewInternals
        }

        It 'rejects HTTP <Code> on <Read> before inspecting its valid body' -ForEach @(
            @{ Read = 'Admin'; Code = 206; Inspected = 0 }
            @{ Read = 'Inventory'; Code = 206; Inspected = 1 }
            @{ Read = 'Admin'; Code = 201; Inspected = 0 }
            @{ Read = 'Inventory'; Code = 204; Inspected = 1 }
        ) {
            $status[$Read] = $Code
            Mock Test-PurviewUnexpectedHtmlResponse { $false } -ModuleName PurviewInternals
            $received = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy | ForEach-Object { $received.Add($_) } } |
                Should -Throw 'Unable to verify DLP rule relationships.*'
            $received.Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times ($Inspected + 1)
            Should -Invoke Test-PurviewUnexpectedHtmlResponse -ModuleName PurviewInternals -Exactly -Times $Inspected
        }

        It 'rejects conflicting Guid and <Member> inventory members before output' -ForEach @(
            @{ Member = 'Guid' }
            @{ Member = 'guid' }
        ) {
            # The last GUID matches the scoped read. Decoding with last-key-wins would accept it.
            Mock Invoke-WebRequest {
                @{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"ResultData":[{"Name":"Pilot","Guid":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","' +
                        $Member + '":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"}]}'
                }
            } -ModuleName PurviewInternals -ParameterFilter { $Uri -notlike '*/InvokeCommand' }

            $received = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy | ForEach-Object { $received.Add($_) } } |
                Should -Throw 'Unable to verify DLP rule relationships.*'
            $received.Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 2
        }

        It 'keeps timestamp names literal for output and exact matching on HTTP 200' {
            $row = Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity $timestamp
            $row.Name | Should -BeOfType [string]
            $row.Name | Should -BeExactly $timestamp
            Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity '2026-12-28T23:02:03.450Z' | Should -BeNullOrEmpty
        }

        It 'keeps default inventory HTTP and date handling for legacy reads' {
            $status.Inventory = 206
            (Get-PurviewDlpComplianceRule).Name | Should -BeOfType [datetime]
        }
    }

    Context 'DLP distribution detail' {
        BeforeEach {
            $policy = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            $detail = @{
                Guid = $policy; ExchangeObjectId = $policy; Name = 'Pilot'; IsSimulationPolicy = $true
                SimulationStatus = 'Expired'; MatchedItemsCount = 0; TotalItemsCount = 0
                DistributionStatus = 'Success'; DistributionSyncStatus = 'Success'
                LastStatusUpdateTime = '2026-12-29T01:02:03.4500000+02:00'
                RuleMatchBlob = 'private-detail'; DistributionResults = @(); ErrorMetadata = $null
            }
            $wire = @{ value = @($detail); '@adminapi.warnings' = @() }
            $http = @{ Code = 200 }
            Mock Invoke-WebRequest {
                $content = ConvertTo-Json -InputObject $wire -Depth 8 -Compress
                if ($http.Duplicate) { $content = $content.Replace('"MatchedItemsCount":0', '"MatchedItemsCount":3,"MatchedItemsCount":0') }
                @{ StatusCode = $http.Code; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
            } -ModuleName PurviewInternals
        }

        It 'reads the exact policy once and returns diagnostics without match data' {
            $result = @(Get-PurviewDlpCompliancePolicy -AdminDetail -Identity "{$policy}" -TenantId override)
            $result | Should -HaveCount 1
            $row = $result[0]
            $row.PSObject.TypeNames[0] | Should -BeExactly PurviewPortal.DlpCompliancePolicyDiagnostics
            $row.Guid | Should -BeExactly $policy
            $row.SimulationStatus | Should -BeExactly Expired
            $row.MatchedItemsCount | Should -Be 0
            $row.LastStatusUpdateTime | Should -BeExactly $detail.LastStatusUpdateTime
            $row.DistributionResultsAvailability | Should -BeExactly Empty
            $row.ErrorMetadataAvailability | Should -BeExactly Null
            $row.PSObject.Properties.Name | Should -Not -Contain RuleMatchBlob
            ($row | ConvertTo-Json) | Should -Not -Match 'private-detail'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $inputData = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
                $Method -eq 'Post' -and $Uri -like '*/admin/Beta/override/InvokeCommand' -and
                    $inputData.CmdletName -ceq 'Get-DlpCompliancePolicy' -and $inputData.Parameters.Count -eq 2 -and
                    $inputData.Parameters.Identity -ceq $policy -and $inputData.Parameters.DistributionDetail -is [bool] -and
                    $inputData.Parameters.DistributionDetail
            }
        }

        Context 'SharePoint site scope' {
            BeforeEach {
                $siteUrl = 'https://contoso.sharepoint.com/sites/pilot'
                $detail.SharePointLocation = @(@{ Name = 'All'; Workload = 'SharePoint'; DisplayName = 'private-site' })
                $detail.SharePointLocationException = @()
                $detail.SharePointAdaptiveScopes = @()
                $lookup = @{ AdminDetail = $true; Identity = $policy; SharePointSite = $siteUrl }
            }

            It 'projects only configured scope from the same policy read' {
                $row = Get-PurviewDlpCompliancePolicy @lookup
                $row.SharePointScope | Should -BeExactly IncludedByAll
                $row.DistributionStatus | Should -BeExactly Success
                ($row | ConvertTo-Json) | Should -Not -Match 'private-site|sharepoint.com'
                Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
                Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -ParameterFilter {
                    $Body -match 'sharepoint.com' -or $Uri -match 'sharepoint.com'
                }
                $ordinary = Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy
                $ordinary.PSObject.Properties.Name | Should -Not -Contain SharePointScope
            }

            It 'matches the configured URL independent of mode and ignores display names' {
                $detail.Mode = 'Disable'
                $detail.SharePointLocation = @(@{ Name = "$siteUrl/"; Workload = 'SharePoint' })
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly IncludedExplicitly
                $detail.SharePointLocation[0].DisplayName = $siteUrl
                $detail.SharePointLocation[0].Name = "$siteUrl-other"
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly NotIncluded
                $detail.SharePointLocation = @()
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly NotIncluded
            }

            It 'checks exceptions before all-site inclusion and marks adaptive scope unsupported' {
                $detail.SharePointLocationException = @(@{ Name = $siteUrl.ToUpperInvariant(); Workload = 'SharePoint' })
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly Excluded
                $detail.SharePointLocationException = @()
                $detail.SharePointAdaptiveScopes = @('private-site')
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly Unsupported
            }

            It 'honors an explicit exception despite <case>' -ForEach @(
                @{ Case = 'missing inclusions' }
                @{ Case = 'invalid inclusion binding' }
                @{ Case = 'adaptive scope' }
            ) {
                $detail.SharePointLocationException = @(@{ Name = $siteUrl; Workload = 'SharePoint' })
                switch ($Case) {
                    'missing inclusions' { $detail.Remove('SharePointLocation') }
                    'invalid inclusion binding' { $detail.SharePointLocation[0].Workload = 'OneDrive' }
                    'adaptive scope' { $detail.SharePointAdaptiveScopes = @('private-site') }
                }
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly Excluded
            }

            It 'reports unknown for <case>' -ForEach @(
                @{ Case = 'missing exceptions' }
                @{ Case = 'malformed exception' }
                @{ Case = 'unresolved alongside All' }
                @{ Case = 'wrong workload' }
                @{ Case = 'missing adaptive evidence' }
                @{ Case = 'late null binding' }
                @{ Case = 'nested binding' }
            ) {
                switch ($Case) {
                    'missing exceptions' { $detail.Remove('SharePointLocationException') }
                    'malformed exception' { $detail.SharePointLocationException = 'All' }
                    'unresolved alongside All' { $detail.SharePointLocation += @{ Name = 'private-site'; Workload = 'SharePoint' } }
                    'wrong workload' { $detail.SharePointLocation[0].Workload = 'OneDrive' }
                    'missing adaptive evidence' { $detail.Remove('SharePointAdaptiveScopes') }
                    'late null binding' { $detail.SharePointLocation += $null }
                    'nested binding' { $detail.SharePointLocation = ,@($detail.SharePointLocation) }
                }
                (Get-PurviewDlpCompliancePolicy @lookup).SharePointScope | Should -BeExactly Unknown
            }

            It 'requires Admin detail and a literal HTTPS site before dispatch' {
                { Get-PurviewDlpCompliancePolicy -Identity $policy -SharePointSite $siteUrl } | Should -Throw
                foreach ($invalid in 'All', 'http://example.com/site', "${siteUrl}?x=1", "$siteUrl#fragment", 'https://user@example.com', '') {
                    $lookup.SharePointSite = $invalid
                    { Get-PurviewDlpCompliancePolicy @lookup } | Should -Throw
                }
                Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0
            }
        }

        It 'preserves null simulation counters for a regular policy' {
            $detail.IsSimulationPolicy = $false
            $detail.SimulationStatus = $detail.MatchedItemsCount = $detail.TotalItemsCount = $null
            $row = Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy
            $row.IsSimulationPolicy | Should -BeFalse
            $row.PSObject.Properties.Name | Should -Contain MatchedItemsCount
            $null -eq $row.MatchedItemsCount | Should -BeTrue
        }

        It 'rejects <Case> before dispatch' -ForEach @(
            @{ Case = 'missing ID'; Options = @{} }
            @{ Case = 'name'; Options = @{ Identity = 'Pilot' } }
            @{ Case = 'empty GUID'; Options = @{ Identity = [guid]::Empty } }
            @{ Case = 'raw'; Options = @{ Raw = $true } }
            @{ Case = 'summary'; Options = @{ Summary = $true } }
            @{ Case = 'diagnostics'; Options = @{ WithDiagnostics = $true } }
            @{ Case = 'status'; Options = @{ Status = $true } }
        ) {
            if ($Case -in 'raw', 'summary', 'diagnostics', 'status') { $Options.Identity = $policy }
            { Get-PurviewDlpCompliancePolicy -AdminDetail @Options } | Should -Throw '-AdminDetail requires*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'rejects <_> without fallback or partial output' -ForEach @(
            'wrong GUID', 'conflicting Exchange ID', 'duplicate rows', 'empty rows', 'wrong envelope',
            'warning', 'OData warning', 'pending page', 'count mismatch', 'negative count', 'missing flag', 'missing status',
            'duplicate member', 'HTTP 206', 'service error'
        ) {
            switch ($_) {
                'wrong GUID' { $detail.Guid = $detail.ExchangeObjectId = [guid]::NewGuid().ToString() }
                'conflicting Exchange ID' { $detail.ExchangeObjectId = [guid]::NewGuid().ToString() }
                'duplicate rows' { $wire.value += $detail }
                'empty rows' { $wire.value = @() }
                'wrong envelope' { $wire = @{ ResultData = @($detail) } }
                'warning' { $wire['@adminapi.warnings'] = @('private-detail') }
                'OData warning' { $wire['@odata.warnings'] = @('private-detail') }
                'pending page' { $wire['@odata.nextLink'] = 'private-detail' }
                'count mismatch' { $wire.RecordCount = -1 }
                'negative count' { $detail.MatchedItemsCount = -1 }
                'missing flag' { $detail.Remove('IsSimulationPolicy') }
                'missing status' { $detail.Remove('DistributionStatus') }
                'duplicate member' { $http.Duplicate = $true }
                'HTTP 206' { $http.Code = 206 }
                'service error' { $wire.ErrorMessage = 'private-detail' }
            }
            $rows = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy -ErrorAction Ignore |
                ForEach-Object { $rows.Add($_) } } | Should -Throw 'Unable to verify DLP policy distribution detail.*'
            $rows.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-detail'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        }

        It 'rejects an unsafe tenant segment <_> without dispatch' -ForEach @(
            'a/b', 'a\b', 'a?b', 'a#b', '..', 'a%2fb', "a`nb"
        ) {
            $target = $_
            { Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy -TenantId $target } |
                Should -Throw 'Unable to verify*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'still binds the short Debug option to the common parameter' {
            $result = Get-PurviewDlpCompliancePolicy -D -Identity $policy 5>$null
            $result.Name | Should -BeExactly Pilot
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Get' -and $Uri -like '*/di/find/DlpCompliancePolicy*'
            }
        }

        It 'discards detail after a session replacement without revision change' {
            Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
                & (Get-Module PurviewInternals) {
                    $script:purviewPortalSession.Dispose()
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                }
                $wire
            }
            { Get-PurviewDlpCompliancePolicy -AdminDetail -Identity $policy } | Should -Throw 'Unable to verify*'
            InModuleScope PurviewInternals {
                $script:purviewPortalSession.Cookies.Count | Should -Be 0
            }
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 1 -Exactly
        }
    }

    Context 'DLP policy map' {
        BeforeEach {
            $first = 'abcdefab-1111-1111-1111-111111111111'
            $second = '22222222-2222-2222-2222-222222222222'
            $ruleId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            $extra = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
            $status = @{ ResultData = @(
                @{ Guid = $first; Name = 'Pilot'; Mode = 'Enable'; FailedLocations = 2; DistributionStatus = 'Pending' }
                @{ Guid = $second; Name = 'Pilot' }
            ) }
            $rules = @{ ResultData = @(
                @{ Name = 'Rule'; Guid = $ruleId; Policy = [guid]::Empty; Comment = 'PRIVATE' }
                @{ Name = 'Rule'; Guid = $extra }
            ) }
            $immutable = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
            $firstRule = @{ Guid = "{$ruleId}"; Policy = $first }
            $lastScope = @{ value = @() }
            Mock Invoke-PurviewRegisteredRoute {
                if ($Name -eq 'GetDlpCompliancePolicy') { return $status }
                if ($Name -eq 'GetDlpComplianceRule') { return $rules }
                throw 'Unexpected read'
            } -ModuleName PurviewInternals
            Mock Invoke-PurviewAdminApiCommand {
                if ($Parameters.policy -eq $first) { return @{ value = @($firstRule) } }
                $lastScope
            } -ModuleName PurviewInternals
        }

        It 'keeps conflicting scoped and inventory states separate without extra reads' {
            $firstRule.Disabled = $true
            $rules.ResultData[0].Disabled = $false
            $rules.ResultData[1].Disabled = $true
            $map = @(Get-PurviewDlpPolicyMap -CompareRuleState)
            $map.Count | Should -Be 3
            $map[0].Relationship | Should -BeExactly Verified
            $map[0].ScopedDisabled | Should -BeOfType ([bool])
            $map[0].ScopedDisabled | Should -BeTrue
            $map[0].InventoryDisabled | Should -BeOfType ([bool])
            $map[0].InventoryDisabled | Should -BeFalse
            $map[1].Relationship | Should -BeExactly NoRulesReturned
            $map[1].PSObject.Properties.Name | Should -Contain ScopedDisabled
            $map[1].PSObject.Properties.Name | Should -Contain InventoryDisabled
            $null -eq $map[1].ScopedDisabled | Should -BeTrue
            $null -eq $map[1].InventoryDisabled | Should -BeTrue
            $map[2].Relationship | Should -BeExactly Unresolved
            $null -eq $map[2].ScopedDisabled | Should -BeTrue
            $map[2].InventoryDisabled | Should -BeTrue
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 2 -Exactly
        }

        It 'preserves missing and null states alongside optional identifiers' {
            $firstRule.Disabled = $false
            $firstRule.ImmutableId = $immutable
            $firstRule.ExternalScenarioDependancies = @()
            $rules.ResultData[0].Disabled = $null
            $map = @(Get-PurviewDlpPolicyMap -CompareRuleState -WithAlertPolicyId -IncludeRuleImmutableId)
            $map[0].RuleImmutableId | Should -Be ([guid]$immutable)
            $map[0].ScopedDisabled | Should -BeOfType ([bool])
            $map[0].ScopedDisabled | Should -BeFalse
            $null -eq $map[0].InventoryDisabled | Should -BeTrue
            $null -eq $map[2].InventoryDisabled | Should -BeTrue
            $firstRule.Remove('Disabled')
            $map = @(Get-PurviewDlpPolicyMap -CompareRuleState)
            $null -eq $map[0].ScopedDisabled | Should -BeTrue
        }

        It 'rejects non-Boolean <source> state atomically only when requested' -ForEach @(
            @{ Source = 'scope' }
            @{ Source = 'scope array' }
            @{ Source = 'inventory' }
            @{ Source = 'unresolved' }
        ) {
            switch ($Source) {
                'scope' { $firstRule.Disabled = 'false' }
                'scope array' { $firstRule.Disabled = @($false) }
                'inventory' { $rules.ResultData[0].Disabled = 0 }
                'unresolved' { $rules.ResultData[1].Disabled = @($true) }
            }
            $emitted = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpPolicyMap -CompareRuleState | ForEach-Object { $emitted.Add($_) } } |
                Should -Throw 'Unable to verify the DLP policy map*'
            $emitted.Count | Should -Be 0
            $defaultMap = @(Get-PurviewDlpPolicyMap)
            $defaultMap.Count | Should -Be 3
            $defaultMap[0].PSObject.Properties.Name | Should -Not -Contain ScopedDisabled
            $defaultMap[0].PSObject.Properties.Name | Should -Not -Contain InventoryDisabled
        }

        It 'projects a scoped alert policy GUID only when requested without additional reads' {
            $firstRule.ImmutableId = $immutable
            $firstRule.ExternalScenarioDependancies = @([pscustomobject]@{ _key = 'ProtectionAlertId'; _value = "{$($extra.ToUpperInvariant())}"; '_value@odata.type' = 'PRIVATE' })
            $map = @(Get-PurviewDlpPolicyMap -WithAlertPolicyId -IncludeRuleImmutableId)
            $map.Count | Should -Be 3
            $map[0].AlertPolicyId | Should -BeOfType ([guid])
            $map[0].AlertPolicyId | Should -Be ([guid]$extra)
            $map[0].RuleImmutableId | Should -Be ([guid]$immutable)
            foreach ($row in $map[1..2]) {
                $row.PSObject.Properties.Name | Should -Contain AlertPolicyId
                $null -eq $row.AlertPolicyId | Should -BeTrue
            }
            ($map | ConvertTo-Json) | Should -Not -Match 'PRIVATE|ExternalScenarioDependancies'
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 2 -Exactly
        }

        It 'returns null for an empty scoped alert policy dependency array' {
            $firstRule.ExternalScenarioDependancies = @()
            $map = @(Get-PurviewDlpPolicyMap -WithAlertPolicyId)
            $map[0].PSObject.Properties.Name | Should -Contain AlertPolicyId
            $null -eq $map[0].AlertPolicyId | Should -BeTrue
            $map[0].PSObject.Properties.Name | Should -Not -Contain RuleImmutableId
        }

        It 'keeps a scoped alert policy ID local to its own rule' {
            $firstRule.ExternalScenarioDependancies = @(@{ _key = 'ProtectionAlertId'; _value = $immutable })
            $lastScope.value = @(@{ Guid = $extra; Policy = $second; ExternalScenarioDependancies = @() })
            $map = @(Get-PurviewDlpPolicyMap -WithAlertPolicyId)
            $map.Count | Should -Be 2
            $map[0].AlertPolicyId | Should -Be ([guid]$immutable)
            $null -eq $map[1].AlertPolicyId | Should -BeTrue
        }

        It 'rejects <_> scoped alert policy evidence atomically and keeps default output unchanged' -ForEach @(
            'missing','null','scalar','nested','wrong key','array key','missing target','invalid','zero','multiple','duplicate across rules'
        ) {
            $firstRule.ExternalScenarioDependancies = @(@{ _key = 'ProtectionAlertId'; _value = $immutable })
            $link = @{ _key = 'ProtectionAlertId'; _value = $ruleId }
            $late = @{ Guid = $extra; Policy = $second; ExternalScenarioDependancies = @($link) }
            $lastScope.value = @($late)
            switch ($_) {
                'missing' { $late.Remove('ExternalScenarioDependancies') }
                'null' { $late.ExternalScenarioDependancies = $null }
                'scalar' { $late.ExternalScenarioDependancies = $link }
                'nested' { $late.ExternalScenarioDependancies = ,@($link) }
                'wrong key' { $link._key = "Protection$([char]0xad)AlertId" }
                'array key' { $link._key = @('ProtectionAlertId') }
                'missing target' { $link.Remove('_value') }
                'invalid' { $link._value = 'private-alert-id' }
                'zero' { $link._value = [guid]::Empty.ToString() }
                'multiple' { $late.ExternalScenarioDependancies = @($link, $link) }
                'duplicate across rules' { $link._value = "{$($immutable.ToUpperInvariant())}" }
            }
            $rows = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpPolicyMap -WithAlertPolicyId | ForEach-Object { $rows.Add($_) } } |
                Should -Throw 'Unable to verify the DLP policy map.*'
            $rows.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-alert-id'
            $default = @(Get-PurviewDlpPolicyMap)
            $default.Count | Should -Be 2
            $default[0].PSObject.Properties.Name | Should -Not -Contain AlertPolicyId
        }

        It 'adds the scoped immutable rule ID only for verified matches without extra reads' {
            $firstRule.ImmutableId = "{$($immutable.ToUpperInvariant())}"
            $rules.ResultData[0].ImmutableId = [guid]::Empty.ToString()
            $rules.ResultData[1].ImmutableId = $extra
            $map = @(Get-PurviewDlpPolicyMap -IncludeRuleImmutableId)
            $map.Count | Should -Be 3
            $map[0].RuleGuid | Should -Be ([guid]$ruleId)
            $map[0].RuleImmutableId | Should -BeOfType ([guid])
            $map[0].RuleImmutableId | Should -Be ([guid]$immutable)
            foreach ($row in $map[1..2]) {
                $row.PSObject.Properties.Name | Should -Contain RuleImmutableId
                $null -eq $row.RuleImmutableId | Should -BeTrue
            }
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 2 -Exactly
        }

        It 'matches assigned immutable rule IDs across both scopes and preserves row order' {
            $firstRule.ImmutableId = [guid]$immutable
            $rules.ResultData[0].ImmutableId = "{$immutable}"
            $other = 'dddddddd-dddd-dddd-dddd-dddddddddddd'
            $lastScope.value = @(@{ Guid = $extra; Policy = $second; ImmutableId = $other })
            $map = @(Get-PurviewDlpPolicyMap -IncludeRuleImmutableId)
            ($map.RuleImmutableId -join ',') | Should -Be "$immutable,$other"
        }

        It 'rejects an immutable rule ID claimed by an unresolved inventory rule' {
            $firstRule.ImmutableId = $immutable
            $rules.ResultData[1].ImmutableId = "{$($immutable.ToUpperInvariant())}"
            $rows = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpPolicyMap -IncludeRuleImmutableId | ForEach-Object { $rows.Add($_) } } |
                Should -Throw 'Unable to verify the DLP policy map.*'
            $rows.Count | Should -Be 0
            @(Get-PurviewDlpPolicyMap) | Should -HaveCount 3
        }

        It 'rejects <_> immutable rule IDs before emitting any map rows' -ForEach @('missing','zero','malformed','duplicate','conflicting') {
            $firstRule.ImmutableId = $immutable
            $other = @{ Guid = $extra; Policy = $second }
            $lastScope.value = @($other)
            switch ($_) {
                'zero' { $other.ImmutableId = [guid]::Empty }
                'malformed' { $other.ImmutableId = 'private-invalid-id' }
                'duplicate' { $other.ImmutableId = "{$immutable}" }
                'conflicting' {
                    $other.ImmutableId = 'dddddddd-dddd-dddd-dddd-dddddddddddd'
                    $rules.ResultData[1].ImmutableId = $extra
                }
            }
            $rows = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpPolicyMap -IncludeRuleImmutableId | ForEach-Object { $rows.Add($_) } } |
                Should -Throw 'Unable to verify the DLP policy map.*'
            $rows.Count | Should -Be 0
        }

        It 'joins by GUID and separates empty scopes from unmatched inventory in N + 2 reads' {
            $map = @(Get-PurviewDlpPolicyMap -TenantId override -MaxPolicies 2)
            $map.Count | Should -Be 3
            ($map.Relationship -join ',') | Should -Be 'Verified,NoRulesReturned,Unresolved'
            $map[0].PSObject.TypeNames[0] | Should -Be 'PurviewPortal.DlpPolicyMapEntry'
            ($map[0].PSObject.Properties.Name -join ',') | Should -Be 'Relationship,PolicyName,PolicyGuid,RuleName,RuleGuid,Mode,DistributionStatus,DistributionSyncStatus,FailedLocations'
            $map[0].PolicyGuid | Should -Be ([guid]$first)
            $map[0].RuleGuid | Should -Be ([guid]$ruleId)
            $map[0].FailedLocations | Should -Be 2
            $map[0].DistributionStatus | Should -Be Pending
            $map[1].PolicyGuid | Should -Be ([guid]$second)
            $map[1].RuleGuid | Should -BeNullOrEmpty
            $map[2].PolicyGuid | Should -BeNullOrEmpty
            $map[2].RuleGuid | Should -Be ([guid]$extra)
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
                $RequireHttp200 -and $ValidateJsonMemberNames -and $PreserveJsonArray -and $PreserveJsonDateStrings -and $WebSession -and $TenantId -eq 'override'
            }
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
                $RequireHttp200 -and $PreserveJsonArray -and $PreserveJsonDateStrings -and $WebSession -and $TenantId -eq 'override'
            }
        }

        It 'matches normalized status GUIDs to distinct scopes with the same policy name' {
            $status.ResultData[0].Guid = "{$($first.ToUpperInvariant())}"
            $lastScope.value = @(@{ Guid = $extra; Policy = $second })
            $rules.ResultData[1].Policy = $second
            $map = @(Get-PurviewDlpPolicyMap)
            ($map.Relationship -join ',') | Should -Be 'Verified,Verified'
            ($map.PolicyGuid -join ',') | Should -Be "$first,$second"
            ($map.RuleGuid -join ',') | Should -Be "$ruleId,$extra"
        }

        It 'redacts a <_> failure from the message and error history' -ForEach @('status','inventory') {
            $route = if ($_ -eq 'status') { 'GetDlpCompliancePolicy' } else { 'GetDlpComplianceRule' }
            Mock Invoke-PurviewRegisteredRoute { throw "private-map-$Name-fixture" } -ModuleName PurviewInternals -ParameterFilter { $Name -eq $route }
            $expected = if ($_ -eq 'status') { 'Unable to read complete DLP policy status for the map.' }
                        else { 'Unable to verify the DLP policy map. Check the connection and retry with complete, consistent rule data.' }
            { Get-PurviewDlpPolicyMap } | Should -Throw $expected
            ($global:Error | Out-String) | Should -Not -Match "private-map-$route-fixture"
        }

        It 'rejects duplicate policy GUIDs before any scope reads' {
            $status.ResultData[1].Guid = $first
            { Get-PurviewDlpPolicyMap } | Should -Throw 'Unable to read complete DLP policy status for the map.'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0
        }

        It 'still reports inventory when policy status is empty' {
            $status.ResultData = @()
            (@(Get-PurviewDlpPolicyMap).Relationship -join ',') | Should -Be 'Unresolved,Unresolved'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0
        }

        It 'refuses to truncate the policy list before any rule reads' {
            { Get-PurviewDlpPolicyMap -MaxPolicies 1 } | Should -Throw '*MaxPolicies*'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly
        }

        It 'stops before rule reads if the session changes during policy status' {
            Mock Invoke-PurviewRegisteredRoute {
                & (Get-Module PurviewInternals) {
                    $script:purviewPortalSession.Dispose()
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                }
                $status
            } -ModuleName PurviewInternals
            { Get-PurviewDlpPolicyMap } | Should -Throw 'Unable to read complete DLP policy status for the map.'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly
        }

        It 'stops after scope <_> if the session changes without a revision change' -ForEach @(1, 2) {
            $replaceAt = $_
            $scope = @{ Count = 0 }
            Mock Invoke-PurviewAdminApiCommand {
                $scope.Count++
                if ($scope.Count -eq $replaceAt) {
                    & (Get-Module PurviewInternals) {
                        $script:purviewPortalSession.Dispose()
                        $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    }
                }
                @{ value = @() }
            } -ModuleName PurviewInternals
            { Get-PurviewDlpPolicyMap } | Should -Throw 'Unable to verify the DLP policy map*'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times $replaceAt
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1
        }

        It 'emits no partial map on <_>' -ForEach @('duplicate scoped rule','partial scope','missing rule','invalid unresolved name','changed connection','conflicting inventory parent','missing scope key') {
            switch ($_) {
                'duplicate scoped rule' { $lastScope.value = @(@{ Guid = $ruleId; Policy = $second }) }
                'partial scope' { $lastScope.IsTruncated = $true }
                'missing rule' { $rules.ResultData = @() }
                'invalid unresolved name' { $rules.ResultData[1].Name = "PRIVATE`n" }
                'changed connection' {
                    Mock Invoke-PurviewAdminApiCommand {
                        & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
                        @{ value = @() }
                    } -ModuleName PurviewInternals
                }
                'conflicting inventory parent' { $rules.ResultData[0].Policy = $second }
                'missing scope key' {
                    Mock Get-PurviewDlpRuleMembership { @{ ByPolicy = @{}; Inventory = @{} } } -ModuleName PurviewInternals
                }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpPolicyMap | ForEach-Object { $seen.Add($_) } } | Should -Throw 'Unable to verify the DLP policy map*'
            $seen.Count | Should -Be 0
        }
    }

    Context 'Scoped DLP rule relationships' {
        BeforeEach {
            $policy = '55555555-5555-5555-5555-555555555555'
            $id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            $other = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
            $admin = @{ value = @(@{ Name = 'Private'; Guid = $id; Policy = $policy; ExchangeObjectId = $id }) }
            $inventory = @{ ResultData = @(
                @{ Name = 'Pilot'; Guid = $other; Policy = [guid]::Empty }
                @{ Name = 'Pilot'; Guid = $id; ExchangeObjectId = $id; Policy = [guid]::Empty.ToString(); ParentPolicyName = '' }
            ) }
            Mock Invoke-PurviewAdminApiCommand { $admin } -ModuleName PurviewInternals
            Mock Invoke-PurviewRegisteredRoute { $inventory } -ModuleName PurviewInternals
        }

        It 'pins both reads and projects only the verified relationship by GUID' {
            $row = Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Name pilot -TenantId override
            $row.PSObject.TypeNames[0] | Should -Be 'PurviewPortal.DlpComplianceRuleRelationship'
            ($row.PSObject.Properties.Name -join ',') | Should -Be 'Name,Guid,Policy'
            $row.Name | Should -Be 'Pilot'
            $row.Guid | Should -Be ([guid]$id)
            $row.Policy | Should -Be ([guid]$policy)
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $CmdletName -ceq 'Get-DlpComplianceRule' -and $Parameters.Count -eq 1 -and 'policy' -cin $Parameters.Keys -and
                $Parameters.policy -eq $policy -and $TenantId -eq 'override' -and $PreserveJsonArray -and
                $RefererPath -eq '/datalossprevention/policies' -and $ClientPage -eq 'datalosspreventionpolicies@mip' -and
                $AdditionalHeaders['x-servicetype'] -eq 'Ucc' -and $WebSession
            }
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Name -eq 'GetDlpComplianceRule' -and $TenantId -eq 'override' -and $PreserveJsonArray -and $WebSession
            }
        }

        It 'keeps exact identity aliases and accepts empty scoped arrays' {
            Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity 'Pil*' | Should -BeNullOrEmpty
            (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Guid $id).Name | Should -Be Pilot
            (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Guid "{$id}").Name | Should -Be Pilot
            $inventory.ResultData[1].Guid = "{$id}"
            (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity $id).Name | Should -Be Pilot
            $admin.value = @()
            Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy | Should -BeNullOrEmpty
        }

        It 'normalizes braced scoped rule GUIDs and assigned aliases only' {
            $inventory.ResultData[1].RuleId = $other
            $inventory.ResultData[1].ImmutableId = [guid]::Empty
            foreach ($alias in $id, $other) {
                (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity "{$alias}").Guid | Should -Be ([guid]$id)
            }
            Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity "{$policy}" | Should -BeNullOrEmpty
            Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity ([guid]::Empty.ToString('B')) | Should -BeNullOrEmpty
        }

        It 'only matches scalar string and GUID aliases' {
            $inventory.ResultData[1].Identity = @('alias')
            $inventory.ResultData[1].RuleId = $true
            $inventory.ResultData[1].Id = 17
            $inventory.ResultData[1].ImmutableId = [guid]$other
            foreach ($target in 'alias', 'True', '17', 'Private') {
                Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity $target | Should -BeNullOrEmpty
            }
            (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity $other).Guid | Should -Be ([guid]$id)
        }

        It 'rejects unsafe names even when excluded by identity' {
            foreach ($separator in 0, 10, 127, 133, 8232, 8233) {
                $inventory.ResultData[1].Name = 'Pilot' + [char]$separator + 'Private'
                { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Identity missing } | Should -Throw 'Unable to verify*'
            }
        }

        It 'leaves downstream exceptions intact' {
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy | ForEach-Object { throw 'downstream' } } |
                Should -Throw 'downstream'
        }

        It 'requires explicit success when ResultStatus is present on <_>' -ForEach 'admin','inventory','admin row','inventory row' {
            $payload = switch ($_) {
                'admin' { $admin }
                'inventory' { $inventory }
                'admin row' { $admin.value[0] }
                'inventory row' { $inventory.ResultData[0] }
            }
            foreach ($status in 'PartialSuccess', 'PartialContent', 'Failed', $null, $true, @('Success')) {
                $payload.ResultStatus = $status
                { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy } | Should -Throw 'Unable to verify*'
            }
            $payload.ResultStatus = 'Success'
            (Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy).Name | Should -Be Pilot
        }

        It 'stops before inventory if the session reference changes without a revision change' {
            Mock Invoke-PurviewAdminApiCommand {
                & (Get-Module PurviewInternals) {
                    $script:purviewPortalSession.Dispose()
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                }
                $admin
            } -ModuleName PurviewInternals
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy } | Should -Throw 'Unable to verify*'
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'keeps scoped order for multiple matches with duplicate names and top-level inventory arrays' {
            $admin.value += @{ Guid = $other; Policy = $policy }
            Mock Invoke-PurviewRegisteredRoute { ,$inventory.ResultData } -ModuleName PurviewInternals
            $rows = @(Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Name Pilot)
            $rows.Count | Should -Be 2
            $rows[0].Guid | Should -Be ([guid]$id)
            $rows[1].Guid | Should -Be ([guid]$other)
        }

        It 'rejects incompatible options and zero before either read' {
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Raw } | Should -Throw '*cannot be combined*'
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -Policy x } | Should -Throw '*cannot be combined*'
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid ([guid]::Empty) } | Should -Throw '*nonempty*'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
            Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'fails before filtering or streaming for <_>' -ForEach @(
            'wrong parent','zero parent','zero rule','duplicate','missing','ambiguous','exchange','inventory parent',
            'next link','partial','count','row continuation','inventory error','row error','singleton','array','transport','tenant','revision'
        ) {
            $case = $_
            $admin.value += @{ Guid = $other; Policy = $policy }
            switch ($case) {
                'wrong parent' { $admin.value[1].Policy = $id }
                'zero parent' { $admin.value[1].Policy = [guid]::Empty }
                'zero rule' { $admin.value[1].Guid = [guid]::Empty }
                'duplicate' { $admin.value[1].Guid = $id }
                'missing' { $inventory.ResultData = @($inventory.ResultData[1]) }
                'ambiguous' { $inventory.ResultData += $inventory.ResultData[0] }
                'exchange' { $admin.value[1].ExchangeObjectId = $id }
                'inventory parent' { $inventory.ResultData[0].Policy = $id }
                'next link' { $admin.'@odata.nextLink' = 'Private' }
                'partial' { $inventory.ResultCode = 206 }
                'count' { $inventory.TotalCount = 3 }
                'row continuation' { $inventory.ResultData[0].HasMore = $true }
                'inventory error' { $inventory.ErrorData = @{ Message = 'Private' } }
                'row error' { $admin.value[1].error = @{ message = 'Private' } }
                'singleton' { $admin.value = $admin.value[0] }
                'array' { Mock Invoke-PurviewAdminApiCommand { ,@($admin) } -ModuleName PurviewInternals }
                'transport' { Mock Invoke-PurviewRegisteredRoute { throw 'Private' } -ModuleName PurviewInternals }
                'tenant' { Mock Invoke-PurviewAdminApiCommand { & (Get-Module PurviewInternals) { $script:purviewPortalConnection.TenantId = 'changed' }; $admin } -ModuleName PurviewInternals }
                'revision' { Mock Invoke-PurviewRegisteredRoute { & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }; $inventory } -ModuleName PurviewInternals }
            }
            $received = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpComplianceRule -ScopedPolicyGuid $policy -RuleId $id | ForEach-Object { $received.Add($_) } } |
                Should -Throw 'Unable to verify DLP rule relationships.*'
            $received.Count | Should -Be 0
        }
    }

    It '<Verb> <Kind> skips empty GUIDs before the resource ID' -ForEach @($operations | Where-Object Verb -ne New) {
        Mock Invoke-PurviewAdminApiCommand { @{ value = @() } } -ModuleName PurviewInternals
        $record = @{ Identity = [guid]::Empty; Guid = [guid]::Empty.ToString('B'); Name = 'Other' }
        $record["${Kind}Id"] = 'resource-id'
        $arguments = @{ InputObject = $record; Confirm = $false }
        if ($Verb -eq 'Set') { $arguments.Priority = 0 }

        & "$Verb-PurviewDlpCompliance$Kind" @arguments

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.Identity -eq 'resource-id'
        }
    }

    It '<Verb> <Kind> stops on an OData row error before readback' -ForEach $operations {
        Mock Invoke-PurviewAdminApiCommand {
            @{ value = @(@{ ResultStatus = 'Success' }, @{ error = @{ code = 'Denied'; message = 'private-detail' } }) }
        } -ModuleName PurviewInternals
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') { $arguments.PassThru = $true }

        { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
            Should -Throw "Purview reported that $Verb-DlpCompliance$Kind failed."
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'stops on an OData error beside a matching readback row' {
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') {
                return @{ value = @(@{ Name = 'Shared' }, @{ error = @{ message = 'private-detail' } }) }
            }
            @{ value = @() }
        } -ModuleName PurviewInternals

        { Set-PurviewDlpComplianceRule -Identity Shared -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw 'Set-DlpComplianceRule completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'rejects same-name rule readbacks with <Scenario> on every attempt' -ForEach @(
        @{ Scenario = 'another parent'; Row = @{ Name = 'Shared'; RuleId = 'r1'; PolicyId = 'p2' } }
        @{ Scenario = 'another rule'; Row = @{ Name = 'Shared'; RuleId = 'r2'; PolicyId = 'p1' } }
        @{ Scenario = 'no rule ID'; Row = @{ Name = 'Shared'; PolicyId = 'p1' } }
        @{ Scenario = 'no parent ID'; Row = @{ Name = 'Shared'; RuleId = 'r1' } }
        @{ Scenario = 'no identifiers'; Row = @{ Name = 'Shared' } }
    ) {
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') { return @{ value = @($Row) } }
            @{ value = @() }
        } -ModuleName PurviewInternals
        $rule = @{ Identity = 'Shared'; RuleId = 'r1'; PolicyId = 'p1' }
        { Set-PurviewDlpComplianceRule -InputObject $rule -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw '*PassThru could not confirm a unique record.'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 3 -Exactly -ParameterFilter {
            $CmdletName -eq 'Get-DlpComplianceRule'
        }
    }

    It 'accepts an omitted policy name only when the assigned parent ID matches' {
        $policyId = '11111111-1111-1111-1111-111111111111'
        $rule = @{ RuleId = 'r1'; PolicyId = $policyId; PolicyName = 'Pilot' }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @(@{ RuleId = 'r1'; Policy = $policyId }) } }
            @{ value = @() }
        }
        (Set-PurviewDlpComplianceRule -InputObject $rule -Priority 0 -PassThru -Confirm:$false).RuleId | Should -Be 'r1'
        & (Get-Module PurviewInternals) {
            param($inputRule)
            Test-PurviewDlpInputRulePolicy -InputRule $inputRule -Rule @{ Policy = $inputRule.PolicyId; PolicyName = 'Other' }
            Test-PurviewDlpInputRulePolicy -InputRule $inputRule -Rule @{ PolicyName = 'Pilot' }
        } $rule | Should -Be @($false, $false)
    }

    It 'retries until both input identifiers agree for each rule in an envelope' {
        $rows = [Collections.Generic.Queue[object]]::new()
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r1'; ParentPolicyId = 'p2' })
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r1'; ParentPolicyId = 'p1' })
        $rows.Enqueue(@{ Name = 'Shared'; RuleId = 'r2'; ParentPolicyId = 'p2' })
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -like 'Get-*') { return @{ value = @($rows.Dequeue()) } }
            @{ value = @() }
        } -ModuleName PurviewInternals
        $envelope = @{ ResultData = @(
            @{ Identity = 'Shared'; RuleId = 'r1'; PolicyId = 'p1' }
            @{ Identity = 'Shared'; RuleId = 'r2'; PolicyId = 'p2' }
        ) }
        $result = Set-PurviewDlpComplianceRule -InputObject $envelope -Priority 0 -PassThru -Confirm:$false
        $result.ParentPolicyId | Should -Be @('p1', 'p2')
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'sends the Exchange sender restriction with the disabled policy in one request' {
        $options = @{
            Name = 'Exchange pilot'
            Mode = 'Disable'
            ExchangeLocation = 'All'
            AdditionalParameters = @{ ExchangeSenderMemberOf = @('pilot@example.test') }
        }
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{}; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        New-PurviewDlpCompliancePolicy @options -WhatIf
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        New-PurviewDlpCompliancePolicy @options -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $command = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $command.CmdletName -ceq 'New-DlpCompliancePolicy' -and
                $command.Parameters.Mode -ceq 'Disable' -and
                $command.Parameters.ExchangeLocation -is [array] -and
                $command.Parameters.ExchangeLocation.Count -eq 1 -and
                $command.Parameters.ExchangeLocation[0] -ceq 'All' -and
                $command.Parameters.ExchangeSenderMemberOf -is [array] -and
                $command.Parameters.ExchangeSenderMemberOf.Count -eq 1 -and
                $command.Parameters.ExchangeSenderMemberOf[0] -ceq 'pilot@example.test'
        }
    }

    It 'sends only identity and mode when switching an existing DLP policy to <TargetMode>' -ForEach @(
        @{ TargetMode = 'Enable' }
        @{ TargetMode = 'Disable' }
    ) {
        $policyId = '55555555-5555-5555-5555-555555555555'
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{}; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        Set-PurviewDlpCompliancePolicy -Identity $policyId -Mode $TargetMode -Confirm:$false
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $command = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $command.CmdletName -ceq 'Set-DlpCompliancePolicy' -and
                $command.Parameters.Count -eq 2 -and
                $command.Parameters.Identity -ceq $policyId -and
                $command.Parameters.Mode -ceq $TargetMode
        }
    }

    It '<Verb> policy/rule <Kind> sends the Admin API command and bound parameters' -ForEach $operations {
        $arguments = $Options.Clone()
        $expectedParameters = $Expected.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.AdditionalParameters = @{ AdvancedOption = @('extra'); AnotherOption = $false }
            $expectedParameters.AdvancedOption = @('extra')
            $expectedParameters.AnotherOption = $false
        }
        $expectedCmdlet = "$Verb-DlpCompliance$Kind"
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        & "$Verb-PurviewDlpCompliance$Kind" @arguments -TenantId 'synthetic-override' -Confirm:$false -Verbose:$false |
            Should -BeNullOrEmpty

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            $inputCommand.CmdletName | Should -BeExactly $expectedCmdlet
            $inputCommand.Parameters.Count | Should -Be $expectedParameters.Count
            foreach ($key in $expectedParameters.Keys) {
                $inputCommand.Parameters.Contains($key) | Should -BeTrue
                if ($expectedParameters[$key] -is [array]) {
                    ($inputCommand.Parameters[$key] -is [array]) | Should -BeTrue
                }
                $inputCommand.Parameters[$key] | Should -Be $expectedParameters[$key]
            }
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/synthetic-override/InvokeCommand' -and
                $Method -eq 'Post' -and $Headers['x-tid'] -eq 'synthetic-override' -and
                $Headers['x-servicetype'] -eq 'Ucc' -and $Headers['x-clientpkgversion'] -eq '1.1.722.14' -and
                $Headers['x-clientpage'] -eq 'datalosspreventionpolicies@mip' -and
                $Headers['Referer'] -eq 'https://purview.microsoft.com/datalossprevention/policies'
        }
    }

    It '<Verb> <Kind> pins epoch and revision with or without a tenant override' -ForEach $operations {
        $snapshot = & (Get-Module PurviewInternals) {
            @{ Epoch = $script:purviewDisconnectEpoch; Revision = $script:purviewConnectionRevision }
        }
        Mock Invoke-PurviewDlpComplianceChange {} -ModuleName PurviewInternals
        $arguments = $Options.Clone()
        & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false
        & "$Verb-PurviewDlpCompliance$Kind" @arguments -TenantId 'synthetic-override' -Confirm:$false
        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $ConnectionGuard.Count -eq 2 -and
                [object]::ReferenceEquals($ConnectionGuard.Epoch, $snapshot.Epoch) -and
                [object]::ReferenceEquals($ConnectionGuard.ConnectionRevision, $snapshot.Revision)
        }
    }

    It '<Verb> <Kind> makes zero requests and emits no objects on WhatIf' -ForEach $operations {
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        @(& "$Verb-PurviewDlpCompliance$Kind" @arguments -WhatIf).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        Should -Invoke Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Verb> <Kind> reads back the approved change with PassThru' -ForEach $createsAndUpdates {
        $expectedRead = "Get-DlpCompliance$Kind"
        $readbackParameters = if ($Verb -eq 'New' -and $Kind -eq 'Rule') {
            @{ Policy = $Expected.Policy }
        }
        else {
            @{ Identity = $Expected.Identity ?? $Expected.Name }
        }
        Mock Invoke-WebRequest {
            $cmdlet = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName
            $payload = switch ($cmdlet) {
                'Get-DlpCompliancePolicy' { '{"value":[{"Name":"Devices Pilot","Revision":"readback"}]}' }
                'Get-DlpComplianceRule' {
                    if ((ConvertFrom-Json -InputObject $Body).CmdletInput.Parameters.Policy) {
                        '{"value":[{"Name":"Other Rule"},{"Name":"Pilot Rule","Revision":"readback"}]}'
                    }
                    else {
                        '{"value":[{"Name":"Pilot Rule","Revision":"readback"}]}'
                    }
                }
                default { '{"value":[{"Name":"write response"}]}' }
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
        } -ModuleName PurviewInternals

        $records = @(& "$Verb-PurviewDlpCompliance$Kind" @Options -PassThru -Confirm:$false)

        $records.Count | Should -Be 1
        $records[0].Revision | Should -Be 'readback'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $inputCommand = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
            if ($inputCommand.CmdletName -ne $expectedRead) { return $false }
            foreach ($key in $readbackParameters.Keys) {
                $inputCommand.Parameters[$key] | Should -Be $readbackParameters[$key]
            }
            $Uri -eq 'https://purview.microsoft.com/apiproxy/admin/Beta/synthetic-default-tenant/InvokeCommand'
        }
    }

    It '<Verb> <Kind> rejects blank or reserved AdditionalParameters keys' -ForEach $createsAndUpdates {
        foreach ($key in @('', ' ', 'pRiOrItY', 'TenantId', 'Confirm', 'Name')) {
            $arguments = $Options.Clone()
            $arguments.AdditionalParameters = @{ $key = 'invalid' }
            { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
                Should -Throw '*AdditionalParameters*'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects an update without changes for <Kind>' -ForEach @(@{ Kind = 'Policy' }, @{ Kind = 'Rule' }) {
        { & "Set-PurviewDlpCompliance$Kind" -Identity 'synthetic' -AdditionalParameters @{} -Confirm:$false } |
            Should -Throw '*at least one update parameter*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'allows an update using only additional parameters' {
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdditionalParameters @{ AdvancedOption = $false } -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-DlpComplianceRule' -and $Parameters.ContainsKey('AdvancedOption') -and
                $Parameters.AdvancedOption -eq $false
        }
    }

    It 'serializes an AdvancedRule <Shape> as a JSON object' -ForEach @(
        @{ Shape = 'hashtable'; AdvancedRule = @{ Condition = 'synthetic' } }
        @{ Shape = 'custom object'; AdvancedRule = [pscustomobject]@{ Condition = 'synthetic' } }
    ) {
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdvancedRule $AdvancedRule -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.AdvancedRule -ceq '{"Condition":"synthetic"}'
        }
    }

    It 'forwards JSON text returned by <Source> without encoding it again' -ForEach @(
        @{ Source = 'a literal' }
        @{ Source = 'Get-Content -Raw' }
        @{ Source = 'ConvertTo-Json' }
        @{ Source = 'Write-Output' }
    ) {
        $json = '{"Condition":"synthetic"}'
        $value = switch ($Source) {
            'Get-Content -Raw' {
                $jsonFile = Join-Path $TestDrive 'advanced-rule.json'
                Set-Content -LiteralPath $jsonFile -Value $json -NoNewline
                Get-Content -LiteralPath $jsonFile -Raw
            }
            'ConvertTo-Json' { ConvertTo-Json -InputObject @{ Condition = 'synthetic' } -Compress }
            'Write-Output' { Write-Output $json }
            default { $json }
        }
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

        Set-PurviewDlpComplianceRule -Identity 'Pilot Rule' -AdvancedRule $value -Confirm:$false

        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.AdvancedRule -ceq $json
        }
    }

    It 'rejects <Description> AdvancedRule before dispatch' -ForEach @(
        @{ Description = 'malformed'; RuleValue = '{' }
        @{ Description = 'empty'; RuleValue = '' }
        @{ Description = 'whitespace'; RuleValue = ' ' }
        @{ Description = 'null'; RuleValue = $null }
    ) {
        { New-PurviewDlpComplianceRule -Name 'Pilot Rule' -Policy 'Devices Pilot' -AdvancedRule $RuleValue -Confirm:$false } |
            Should -Throw '*AdvancedRule*JSON*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects a deeply nested <Parameter> before dispatch' -ForEach @(
        @{ Parameter = 'AdvancedRule' }
        @{ Parameter = 'AdditionalParameters' }
    ) {
        $nested = 'leaf'
        for ($level = 0; $level -lt 24; $level++) {
            $nested = @{ Nested = $nested }
        }
        $options = if ($Parameter -eq 'AdvancedRule') {
            @{ AdvancedRule = $nested }
        }
        else {
            @{ AdditionalParameters = @{ SyntheticOption = $nested } }
        }

        { New-PurviewDlpComplianceRule -Name 'Pilot Rule' -Policy 'Devices Pilot' @options -Confirm:$false } |
            Should -Throw '*exceeds the JSON depth limit*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'rejects additional-parameter Identity for a new <Kind>' -ForEach @(
        @{ Kind = 'Policy'; Options = @{ Name = 'Devices Pilot' } }
        @{ Kind = 'Rule'; Options = @{ Name = 'Pilot Rule'; Policy = 'Devices Pilot' } }
    ) {
        { & "New-PurviewDlpCompliance$Kind" @Options -AdditionalParameters @{ Identity = 'Other' } -PassThru -Confirm:$false } |
            Should -Throw '*reserved parameter name*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It '<Verb> <Kind> rejects a <Scenario> PassThru result after a completed write' -ForEach @(
        @{ Verb = 'New'; Kind = 'Policy'; Scenario = 'missing'; Options = @{ Name = 'Target' }; Value = '[]' }
        @{ Verb = 'Set'; Kind = 'Policy'; Scenario = 'unrelated'; Options = @{ Identity = 'Target'; Priority = 0 }; Value = '[{"Name":"Other"}]' }
        @{ Verb = 'New'; Kind = 'Rule'; Scenario = 'DisplayName-only'; Options = @{ Name = 'Target'; Policy = 'Pilot' }; Value = '[{"Name":"Other","DisplayName":"Target"}]' }
        @{ Verb = 'Set'; Kind = 'Rule'; Scenario = 'duplicate'; Options = @{ Identity = 'Target'; Priority = 0 }; Value = '[{"Name":"Target"},{"Name":"target"}]' }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                '{"value":' + $Value + '}'
            }
            else {
                '{"value":[{"Name":"Target"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        { & "$Verb-PurviewDlpCompliance$Kind" @Options -PassThru -Confirm:$false } |
            Should -Throw "$Verb-DlpCompliance$Kind completed, but PassThru could not confirm a unique record."
        $expectedRequests = if ($Scenario -eq 'duplicate') { 2 } else { 4 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times $expectedRequests -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times ($expectedRequests - 2) -Exactly
    }

    It 'rejects a PassThru readback with <Scenario>' -ForEach @(
        @{
            Scenario = 'a policy ID presented as the rule identity'; Command = 'Set-PurviewDlpComplianceRule'
            Options = @{ Identity = 'a0000000-0000-0000-0000-000000000001'; Priority = 0 }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Other","RuleId":"r2","PolicyId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'a rule ID presented as the policy identity'; Command = 'Set-PurviewDlpCompliancePolicy'
            Options = @{ Identity = 'a0000000-0000-0000-0000-000000000001'; Priority = 0 }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Other","PolicyId":"p2","RuleId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'a same-name rule from another policy'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'a0000000-0000-0000-0000-000000000001' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyId":"a0000000-0000-0000-0000-000000000002"}]}'
        }
        @{
            Scenario = 'a rule ID that conflicts with the write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'a0000000-0000-0000-0000-000000000001' }
            WriteResult = '{"value":[{"Name":"Wanted","RuleId":"r1"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","RuleId":"r2","PolicyId":"a0000000-0000-0000-0000-000000000001"}]}'
        }
        @{
            Scenario = 'an assigned ImmutableId that conflicts with the write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[{"Name":"Wanted","Guid":"42a6e5d0-a031-4fe5-b241-1371bf84dbb6","ImmutableId":"11111111-1111-1111-1111-111111111111"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","Guid":"42a6e5d0-a031-4fe5-b241-1371bf84dbb6","ImmutableId":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a policy ID that conflicts with the rule write result'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyId":"11111111-1111-1111-1111-111111111111"}]}'
            ReadResult = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyName":"Pilot","PolicyId":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a mismatched PolicyGuid'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = '11111111-1111-1111-1111-111111111111' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyGuid":"22222222-2222-2222-2222-222222222222"}]}'
        }
        @{
            Scenario = 'a mismatched PolicyName'; Command = 'New-PurviewDlpComplianceRule'
            Options = @{ Name = 'Wanted'; Policy = 'Pilot' }
            WriteResult = '{"value":[]}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyName":"Different"}]}'
        }
        @{
            Scenario = 'a policy ID that conflicts with the write result'; Command = 'New-PurviewDlpCompliancePolicy'
            Options = @{ Name = 'Wanted' }
            WriteResult = '{"PolicyId":"p1"}'
            ReadResult = '{"value":[{"Name":"Wanted","PolicyId":"p2"}]}'
        }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                $ReadResult
            }
            else {
                $WriteResult
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        { & $Command @Options -PassThru -Confirm:$false } |
            Should -Throw '*completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'prefers the stable write ID and verifies the owning policy under <Scenario>' -ForEach @(
        @{ Scenario = 'a policy GUID'; OwningPolicy = 'a0000000-0000-0000-0000-000000000001' }
        @{ Scenario = 'a policy name'; OwningPolicy = 'Pilot' }
    ) {
        Mock Invoke-WebRequest {
            $content = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') {
                '{"value":[{"Name":"Canonical name","RuleId":"r1","ParentPolicyName":"Pilot","ParentPolicyId":"a0000000-0000-0000-0000-000000000001"},{"Name":"Wanted","RuleId":"r2"},{"Name":"Wanted"}]}'
            }
            else {
                '{"value":[{"Name":"Wanted","RuleId":"R1"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $content }
        } -ModuleName PurviewInternals

        (New-PurviewDlpComplianceRule -Name 'Wanted' -Policy $OwningPolicy -PassThru -Confirm:$false).RuleId |
            Should -BeExactly 'r1'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'reads back a created rule with placeholder identifiers in the <PlaceholderResponse> response' -ForEach @(
        @{
            PlaceholderResponse = 'write'
            WriteImmutableId = '00000000-0000-0000-0000-000000000000'
            ReadImmutableId = 'ae8e6384-5137-4d55-a497-5d7bb65f64d7'
            WritePolicyId = '00000000-0000-0000-0000-000000000000'
            ReadPolicyId = '11111111-1111-1111-1111-111111111111'
        }
        @{
            PlaceholderResponse = 'readback'
            WriteImmutableId = 'ae8e6384-5137-4d55-a497-5d7bb65f64d7'
            ReadImmutableId = '{00000000-0000-0000-0000-000000000000}'
            WritePolicyId = '11111111-1111-1111-1111-111111111111'
            ReadPolicyId = '{00000000-0000-0000-0000-000000000000}'
        }
    ) {
        $expectedId = '42a6e5d0-a031-4fe5-b241-1371bf84dbb6'
        Mock Invoke-WebRequest {
            $isReadback = (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpComplianceRule'
            $record = @{
                Name = 'Wanted'
                Guid = $expectedId
                ExchangeObjectId = $expectedId
                ImmutableId = if ($isReadback) { $ReadImmutableId } else { $WriteImmutableId }
                PolicyId = if ($isReadback) { $ReadPolicyId } else { $WritePolicyId }
            }
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = ConvertTo-Json -InputObject @{ value = @($record) } -Compress
            }
        } -ModuleName PurviewInternals

        $rule = New-PurviewDlpComplianceRule -Name 'Wanted' -Policy '11111111-1111-1111-1111-111111111111' -PassThru -Confirm:$false

        $rule.Guid | Should -BeExactly $expectedId
        $rule.ExchangeObjectId | Should -BeExactly $expectedId
        $rule.ImmutableId | Should -BeExactly $ReadImmutableId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'recognizes a nested <Field> rejection without disclosing service data' -ForEach @(
        @{ Field = 'ResultStatus'; Record = '{"ResultStatus":"Failed","Message":"synthetic-private"}' }
        @{ Field = 'ErrorMessage'; Record = '{"ErrorMessage":"synthetic-private"}' }
        @{ Field = 'ErrorData'; Record = '{"ErrorData":{"ErrorMessage":"synthetic-private"}}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Record = $Record } {
            param($Record)
            $response = ConvertFrom-Json ('{"value":[{"ResultStatus":"Success"},' + $Record + ']}')
            Get-PurviewAdminApiErrorMessage -Response $response |
                Should -BeExactly 'Purview reported an error in an Admin API result.'
        }

        Mock Invoke-WebRequest {
            $readContent = '{"value":[{"Name":"Wanted"},' + $Record + ']}'
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $readContent }
        } -ModuleName PurviewInternals
        { New-PurviewDlpCompliancePolicy -Name 'Wanted' -PassThru -Confirm:$false } |
            Should -Throw 'Purview reported that New-DlpCompliancePolicy failed.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'accepts nested success records with empty error fields' {
        InModuleScope PurviewInternals {
            $response = ConvertFrom-Json '{"value":[{"ResultStatus":"Success","ErrorMessage":" ","ErrorData":{}},{"ErrorData":[]}]}'
            Get-PurviewAdminApiErrorMessage -Response $response | Should -BeNullOrEmpty
        }
    }

    It 'rejects an Admin API text response containing a JSON error' {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'text/plain' }
                Content = '  {"error":{"message":"synthetic-private-service-data"}}'
            }
        } -ModuleName PurviewInternals

        $failure = { Remove-PurviewDlpComplianceRule -Identity 'Wanted' -Confirm:$false } |
            Should -Throw -PassThru
        $failure.Exception.Message | Should -BeExactly 'Purview reported that Remove-DlpComplianceRule failed.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'filters a bare <Kind> JSON array with ordinal identity comparisons' -ForEach @(
        @{ Kind = 'Policy'; AdditionalFilter = @{} }
        @{ Kind = 'Rule'; AdditionalFilter = @{ Policy = '7' } }
    ) {
        Mock Invoke-WebRequest {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"Name":"Target","Id":1,"PolicyId":7},{"Name":"Other","Id":2,"PolicyId":8}]'
            }
        } -ModuleName PurviewInternals

        (& "Get-PurviewDlpCompliance$Kind" @AdditionalFilter -Identity '1').Name | Should -Be 'Target'
        & "Get-PurviewDlpCompliance$Kind" @AdditionalFilter -Identity '01' | Should -BeNullOrEmpty
        if ($Kind -eq 'Rule') {
            Get-PurviewDlpComplianceRule -Policy '07' | Should -BeNullOrEmpty
        }
    }

    It '<Verb> <Kind> surfaces Admin API rejection without exposing response details' -ForEach $operations {
        $arguments = $Options.Clone()
        if ($Verb -ne 'Remove') {
            $arguments.PassThru = $true
        }
        foreach ($payload in @(
            '{"ErrorData":{"ErrorMessage":"private detail"}}',
            '{"error":{"message":"private detail"}}',
            '{"error":{"code":"private detail"}}',
            '{"ResultStatus":"Failure"}'
        )) {
            Mock Invoke-WebRequest {
                @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
            } -ModuleName PurviewInternals

            { & "$Verb-PurviewDlpCompliance$Kind" @arguments -Confirm:$false } |
                Should -Throw -ExpectedMessage "Purview reported that $Verb-DlpCompliance$Kind failed."
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'blocks dispatch after a <Change> during Admin API request preparation' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'revision change'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Get-PurviewPortalRequestHeader {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
            @{}
        } -ModuleName PurviewInternals

        { Remove-PurviewDlpComplianceRule -Identity 'Pilot Rule' -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'blocks readback after a <Change> during mutation dispatch' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'revision change'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Invoke-WebRequest {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        { New-PurviewDlpCompliancePolicy -Name 'Devices Pilot' -PassThru -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'returns the verified rule when the first readback has <Scenario>' -ForEach @(
        @{ Scenario = 'no records'; FirstStatus = 200 }
        @{ Scenario = 'a transient HTTP 503'; FirstStatus = 503 }
    ) {
        $readbackResponses = [Collections.Generic.Queue[hashtable]]::new()
        $readbackResponses.Enqueue(@{ StatusCode = $FirstStatus; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' })
        $readbackResponses.Enqueue(@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Wanted","RuleId":"r1","PolicyName":"Pilot"}]}' })
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpComplianceRule') {
                return $readbackResponses.Dequeue()
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Wanted","RuleId":"r1"}]}' }
        } -ModuleName PurviewInternals

        (New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false).RuleId |
            Should -BeExactly 'r1'

        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter { $Milliseconds -eq 1500 }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'New-DlpComplianceRule'
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $commandInput = (ConvertFrom-Json -InputObject $Body).CmdletInput
            $commandInput.CmdletName -eq 'Get-DlpComplianceRule' -and $commandInput.Parameters.Policy -eq 'Pilot'
        }
    }

    It 'does not retry readback after HTTP 403' {
        Mock Invoke-WebRequest {
            $statusCode = if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -like 'Get-*') { 403 } else { 200 }
            @{ StatusCode = $statusCode; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals

        { New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false } |
            Should -Throw '*completed, but PassThru could not confirm a unique record.'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'stops retrying readback if the connection changes during the delay (<Change>)' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected*' }
        @{ Change = 'replacement'; ErrorId = 'PurviewPortalConnectionChanged*' }
    ) {
        Mock Invoke-WebRequest {
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
        } -ModuleName PurviewInternals
        Mock Start-Sleep {
            & (Get-Module PurviewInternals) {
                param($ConnectionChange)
                if ($ConnectionChange -eq 'disconnect') {
                    $script:purviewDisconnectEpoch = [object]::new()
                }
                else {
                    $script:purviewConnectionRevision = [object]::new()
                }
            } $Change
        } -ModuleName PurviewInternals

        { New-PurviewDlpComplianceRule -Name 'Wanted' -Policy 'Pilot' -PassThru -Confirm:$false } |
            Should -Throw -ErrorId $ErrorId -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'discards readback results when the active connection changes during readback' {
        Mock Invoke-WebRequest {
            if ((ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -eq 'Get-DlpCompliancePolicy') {
                & (Get-Module PurviewInternals) { $script:purviewConnectionRevision = [object]::new() }
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[{"Name":"Devices Pilot"}]}' }
        } -ModuleName PurviewInternals

        { Set-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw -ErrorId 'PurviewPortalConnectionChanged*' -ExpectedMessage '*A request was already attempted*'
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }

    It 'filters DI policy and rule records and sends the decoded XSRF header' {
        Mock Invoke-WebRequest {
            $payload = if ($Uri -match 'DlpCompliancePolicy') {
                '{"ResultData":[{"Name":"Devices Pilot","Guid":"policy-id"},{"Name":"Other"}]}'
            }
            else {
                '{"ResultData":[{"Name":"Pilot Rule","PolicyId":"policy-id"},{"Name":"Pilot Rule","PolicyId":"other-id"},{"Name":"Other Rule","PolicyId":"policy-id"}]}'
            }
            @{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = $payload }
        } -ModuleName PurviewInternals

        @(Get-PurviewDlpCompliancePolicy).Count | Should -Be 2
        (Get-PurviewDlpCompliancePolicy -Name 'devices pilot').Guid | Should -Be 'policy-id'
        (Get-PurviewDlpCompliancePolicy -Summary -Identity 'policy-id').Name | Should -Be 'Devices Pilot'
        Get-PurviewDlpCompliancePolicy -Identity 'missing' | Should -BeNullOrEmpty
        @(Get-PurviewDlpComplianceRule).Count | Should -Be 3
        @(Get-PurviewDlpComplianceRule -Policy 'policy-id').Count | Should -Be 2
        $rules = @(Get-PurviewDlpComplianceRule -Policy 'policy-id' -Identity 'Pilot Rule')
        $rules.Count | Should -Be 1
        $rules[0].PolicyId | Should -Be 'policy-id'
        Get-PurviewDlpComplianceRule -Identity 'missing' | Should -BeNullOrEmpty

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 8 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -like 'https://purview.microsoft.com/apiproxy/di/find/DlpCompliance*' -and
                $Headers['x-xsrf-token'] -ceq 'fake:token'
        }
    }
}

Describe 'DataInsights DLP getter filter validation' {
    It 'rejects Raw with <Filter> on <Getter> before dispatch' -ForEach @(
        @{ Getter = 'Get-PurviewDlpCompliancePolicy'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Policy' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected dispatch' }
        $arguments = @{ $Filter = 'fixture' }
        { & $Getter -Raw @arguments } | Should -Throw '*-Raw cannot be combined*'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'reports service failures when filtering <Getter> by <Filter>' -ForEach @(
        @{ Getter = 'Get-PurviewDlpCompliancePolicy'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Identity' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Filter = 'Policy' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ErrorData = [pscustomobject]@{ ErrorMessage = 'private-service-message' } }
        }
        $arguments = @{ $Filter = 'fixture' }
        $failure = { & $Getter @arguments } | Should -Throw '*Purview DataInsights reported an error*' -PassThru
        ($failure | Out-String) | Should -Not -Match 'private-service-message'
    }
}

Describe 'DLP mutation target selection' {
    BeforeEach { Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @() } } }

    It 'dispatches the assigned rule identifier even when names overlap' {
        $inputRules = @{ ResultData = @(@{ Identity = 'Same'; RuleId = 'r1' }, @{ Identity = 'Same'; RuleId = 'r2' }) }
        $inputRules | Remove-PurviewDlpComplianceRule -Confirm:$false
        foreach ($id in 'r1','r2') {
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Parameters.Identity -eq $id
            }
        }
    }

    It 'keeps name-only records separate from assigned IDs in the same response' {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -eq 'Get-DlpComplianceRule') {
                return @{ value = @(@{ RuleId = 'r1'; Name = 'First' }, @{ Name = 'Second' }) }
            }
            @{ value = @() }
        }
        $batch = @{ value = @(@{ RuleId = 'r1' }, @{ Name = 'Second' }) }
        $result = $batch | Set-PurviewDlpComplianceRule -Priority 0 -PassThru -Confirm:$false
        $result.Name | Should -Be @('First', 'Second')
        foreach ($id in 'r1','Second') {
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $CmdletName -eq 'Set-DlpComplianceRule' -and $Parameters.Identity -eq $id
            }
        }
    }

    It 'accepts a policy readback with the assigned ID under a new name' {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @(@{ PolicyId = 'p1'; Name = 'New' }) } }
            @{ value = @() }
        }
        $result = @{ PolicyId = 'p1'; Name = 'Old' } | Set-PurviewDlpCompliancePolicy -Priority 0 -PassThru -Confirm:$false
        $result.Name | Should -Be 'New'
    }

    It 'requires the piped policy ID even when the readback name matches (<Scenario>)' -ForEach @(
        @{ Scenario = 'conflicting ID'; Row = @{ PolicyId = 'p2'; Name = 'p1' } }
        @{ Scenario = 'missing ID'; Row = @{ Name = 'p1' } }
    ) {
        Mock Start-Sleep -ModuleName PurviewInternals {}
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Get-*') { return @{ value = @($Row) } }
            @{ value = @() }
        }
        { @{ PolicyId = 'p1' } | Set-PurviewDlpCompliancePolicy -Priority 0 -PassThru -Confirm:$false } |
            Should -Throw '*could not confirm*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Set-DlpCompliancePolicy'
        }
    }

    It 'rejects failed, duplicate and malformed batches before the first dispatch' {
        foreach ($batch in @(
            @{ ResultStatus = 'Failed'; value = @(@{ Name = 'Pilot' }) }
            @{ value = @(@{ RuleId = 'r1' }, @{ RuleId = 'R1' }) }
            @{ value = @(@{ RuleId = 'r1'; Guid = 'g1' }, @{ Guid = 'g1' }) }
            @{ value = @(@{ RuleId = 'r1' }, @{ RuleId = @('r2') }) }
        )) {
            { $batch | Set-PurviewDlpComplianceRule -Priority 0 -Confirm:$false } | Should -Throw
            { $batch | Remove-PurviewDlpComplianceRule -Confirm:$false } | Should -Throw
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }
}
