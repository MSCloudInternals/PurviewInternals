Describe 'Purview report and inventory normalization' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
    }

    It 'rejects DLP insight failure <Json>' -ForEach @(
        @{ Json = '{"ResultCode":"Failed","ResultData":[]}' }
        @{ Json = '{"ResultCode":200,"ResultData":[{"ResultCode":"Failed"}]}' }
        @{ Json = '{"ResultCode":200,"ResultData":[{"ErrorData":{"ErrorMessage":"failure"}}]}' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $Json | ConvertFrom-Json }
        { Get-PurviewDlpAlertInsight } | Should -Throw -ErrorId 'PurviewDlpAlertInsightUnavailable*'
    }

    It 'distinguishes per-policy status from a failed report' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            '{"ResultCode":200,"ResultData":[{"Policies":[{"ResultStatus":"Failed","AlertsGenerated":2}]}]}' | ConvertFrom-Json
        }
        (Get-PurviewDlpAlertInsight).TotalAlertsGenerated | Should -Be 2
    }

    It 'prefers the explicit allowed list over a legacy counterpart' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            '{"ResultData":[{"ApplicationMode":"Allow","SegmentsAllowed":["Allowed"],"SegmentB":"Blocked"}]}' | ConvertFrom-Json
        }
        (Get-PurviewInformationBarrierPolicy).SegmentB | Should -Be Allowed
    }

    It 'infers Allow and selects the first populated counterpart' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ResultData = @([pscustomobject]@{
                Name = 'Policy'
                SegmentsBlocked = $null
                SegmentsAllowed = @($null, ' ', 'Finance')
                SegmentB = $null
            }) }
        }
        $policy = Get-PurviewInformationBarrierPolicy
        $policy.ApplicationMode | Should -Be Allow
        $policy.SegmentB | Should -Be Finance
        $policy.SegmentsBlocked | Should -HaveCount 0
        $policy.SegmentsAllowed | Should -HaveCount 1
    }

    It 'applies received share Id and wildcard Name together' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @(
                [pscustomobject]@{ id = 'one'; name = 'alpha' }
                [pscustomobject]@{ id = 'two'; name = 'beta' }
            ) }
        }
        @(Get-PurviewReceivedShare -Id one -Name 'b*') | Should -HaveCount 0
        (Get-PurviewReceivedShare -Id one -Name 'a*').Id | Should -Be one
    }

    It 'preserves administrative units identified by a display name alone' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @([pscustomobject]@{ displayName = 'West' }) }
        }
        (Get-PurviewAdministrativeUnit).DisplayName | Should -Be 'West'
    }

    It 'withholds <Command> inventory on malformed initial and subsequent pages' -ForEach @(
        @{ Command = 'Get-PurviewAdministrativeUnit'; Collection = 'directory/administrativeUnits' }
        @{ Command = 'Get-PurviewFileQuarantineSite'; Collection = 'sites' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $firstPage }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals { $badPage }
        $received = [Collections.Generic.List[object]]::new()
        foreach ($pageJson in @('null', '{"error":{"message":"failed"}}', '{"value":null}', '{"value":[{}]}',
                '{"value":[{"displayName":" "}]}', '{"value":[{"id":[],"displayName":"West"}]}',
                '{"value":[],"ResultCode":500}', '{"value":{"id":"one"}}')) {
            $badPage = $pageJson | ConvertFrom-Json
            $firstPage = $badPage
            { & $Command | ForEach-Object { $received.Add($_) } } | Should -Throw -ErrorId 'PurviewCollectionResponseInvalid*'
            $firstPage = [pscustomobject]@{
                value = @([pscustomobject]@{ id = 'one' })
                '@odata.nextLink' = "https://graph.microsoft.com/v1.0/${Collection}?page=2"
            }
            { & $Command | ForEach-Object { $received.Add($_) } } | Should -Throw -ErrorId 'PurviewCollectionResponseInvalid*'
        }
        $received.Count | Should -Be 0
    }
}

Describe 'Offline portal bridge projections' {
    BeforeAll {
        . "$PSScriptRoot/../../mcp/bridge/Connection.ps1"
        . "$PSScriptRoot/../../mcp/bridge/Operations.ps1"
        $module = Get-Module PurviewInternals
    }

    It 'matches the scoring summary for missing, null, empty and mixed categories' {
        $record = & $module {
            ConvertTo-PurviewInsiderRiskPolicyScoringRecord ([pscustomobject]@{
                scenario = 'Fixture'
                indicatorGroupingCategories = $null
                extensibleIndicatorGroupingCategories = @()
                extensibleTriggerGroupingCategories = @('one', $null, 'two')
            })
        }
        $summary = ConvertTo-PortalSummary list_insider_risk_policy_scoring_defaults $record
        foreach ($item in $record, $summary) {
            $item.TriggerGroupingCategoryCount | Should -Be $null
            $item.IndicatorGroupingCategoryCount | Should -Be $null
            $item.ExtensibleIndicatorGroupingCategoryCount | Should -Be 0
            $item.ExtensibleTriggerGroupingCategoryCount | Should -Be 2
        }
    }

    It 'distinguishes failed and empty Activity Explorer pages through both interfaces' {
        Mock Assert-Operator {}
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewPageRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ResultCode = $status; ResultData = @(); LastPage = $true }
        }
        $previous = & $module { $script:purviewPortalConnection }
        try {
            & $module { $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'fixture' } }
            $options = @{ days = 1; pageSize = 10 }
            $status = 500
            { Search-PurviewActivityExplorer -AsPage } | Should -Throw '*unavailable*'
            { Invoke-PortalRead search_activity_explorer $options } | Should -Throw '*upstream_failed*'
            $status = 200
            (Search-PurviewActivityExplorer -AsPage).Records | Should -HaveCount 0
            $page = Invoke-PortalRead search_activity_explorer $options
            $page.items | Should -HaveCount 0
            $page.limitReached | Should -BeFalse
        }
        finally {
            & $module { param($Previous) $script:purviewPortalConnection = $Previous } $previous
        }
    }

    It 'only allocates severity-filtered page slots to matching strings' {
        Mock Invoke-ReadCommand {
            [pscustomobject]@{ Name = 'bad'; Severity = $true }
            [pscustomobject]@{ Name = 'valid'; Severity = 'High' }
        }
        $page = Invoke-PortalRead list_alert_policies @{ severity = 'high'; page = 1; pageSize = 1 }
        $page[0].name | Should -Be valid
    }
}
