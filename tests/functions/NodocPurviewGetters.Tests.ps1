Describe 'Insider Risk overview and MCAS connectors' {
    BeforeEach {
        Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = 'connected' } } -ModuleName PurviewInternals
        Mock Get-PurviewPageHeader { @{ Profile = $Page; Tenant = $TenantId } } -ModuleName PurviewInternals
    }

    It 'resolves the tenant, routes and counts <Field> for <Command>' -ForEach @(
        @{ Command = 'Get-PurviewInsiderRiskActivityAggregate'; Field = 'sensitiveLabeledAggregates'; Endpoint = 'activitySensitiveLabeledAggregate' }
        @{ Command = 'Get-PurviewInsiderRiskAgentRiskAggregate'; Field = 'agentRiskLevelAggregates'; Endpoint = 'agentRiskLevelAggregate' }
    ) {
        $payload = [pscustomobject]@{ $Field = @(@{ count = '0' }, @{ count = '8' }) }
        Mock Invoke-PurviewProxyRequest { $payload } -ModuleName PurviewInternals
        $result = & $Command
        $result.TenantId | Should -Be 'connected'
        $result.Count | Should -Be 2
        $result.Aggregates[1].count | Should -BeExactly '8'
        [object]::ReferenceEquals($result.Raw, $payload) | Should -BeTrue
        [object]::ReferenceEquals((& $Command -TenantId 'override' -Raw), $payload) | Should -BeTrue
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $PreserveJsonArray -and $Method -eq 'Get' -and $Headers.Profile -eq 'InsiderRisk' -and $Headers.Tenant -eq $TenantId -and
            $Path -ceq "/insiderrisk/insiderrisk/api/v1.0/$TenantId/overview/$Endpoint"
        }
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter { $TenantId -eq 'override' }

        $payload.$Field = @()
        (& $Command).Count | Should -Be 0
    }

    It 'rejects malformed <Field> envelopes before projection or raw output' -ForEach @(
        @{ Command = 'Get-PurviewInsiderRiskActivityAggregate'; Field = 'sensitiveLabeledAggregates' }
        @{ Command = 'Get-PurviewInsiderRiskAgentRiskAggregate'; Field = 'agentRiskLevelAggregates' }
        @{ Command = 'Get-PurviewMcasAppConnector'; Field = 'data' }
    ) {
        Mock Invoke-PurviewProxyRequest { return ,$payload } -ModuleName PurviewInternals
        foreach ($payload in @(
            $null, 'scalar', 1, $false, @(), @([pscustomobject]@{ $Field = @() }),
            [pscustomobject]@{ other = @() }, @{ $Field.ToUpperInvariant() = @() },
            @{ $Field = $null }, @{ $Field = 'invalid' }, @{ $Field = [pscustomobject]@{ id = 1 } },
            @{ $Field = @(@{ id = 1 }, 'bad') }, @{ $Field = @($null) }
        )) {
            { & $Command } | Should -Throw "*$Field*"
            { & $Command -Raw } | Should -Throw "*$Field*"
        }
    }

    It 'rejects error metadata alongside valid <Field> arrays' -ForEach @(
        @{ Command = 'Get-PurviewInsiderRiskActivityAggregate'; Field = 'sensitiveLabeledAggregates' }
        @{ Command = 'Get-PurviewInsiderRiskAgentRiskAggregate'; Field = 'agentRiskLevelAggregates' }
        @{ Command = 'Get-PurviewMcasAppConnector'; Field = 'data' }
    ) {
        Mock Invoke-PurviewProxyRequest { $payload } -ModuleName PurviewInternals
        foreach ($metadata in @(
            @{ error = $null }
            @{ error = @{ code = 'Denied' } }
            @{ ErrorData = @{ ErrorMessage = 'Denied' } }
            @{ ErrorData = @{ ErrorCode = 403 } }
            @{ ErrorData = @{ details = @(@{ reason = 'Denied' }) } }
            @{ ErrorMessage = 'Denied' }
        )) {
            $payload = @{ $Field = @(@{ id = 1 }) } + $metadata
            { & $Command } | Should -Throw '*error metadata*'
            { & $Command -Raw } | Should -Throw '*error metadata*'
        }
    }

    It 'keeps connector arrays and the raw MCAS envelope' {
        $payload = [pscustomobject]@{ data = @([pscustomobject]@{ id = 'app' }); hasNext = 'false'; total = '1' }
        Mock Invoke-PurviewProxyRequest { $payload } -ModuleName PurviewInternals
        $result = Get-PurviewMcasAppConnector -TenantId 'requested'
        $result.Connectors[0].id | Should -Be 'app'
        $result.HasNext | Should -BeFalse
        $result.Total | Should -BeOfType [int]
        $result.Total | Should -Be 1
        [object]::ReferenceEquals($result.Raw, $payload) | Should -BeTrue
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Path -ceq '/mcas/cas/api/v1/app_connectors/' -and $Method -eq 'Get' -and
            $TenantId -eq 'requested' -and $Headers.Profile -eq 'InsiderRisk' -and $Headers.Tenant -eq $TenantId
        }
        [object]::ReferenceEquals((Get-PurviewMcasAppConnector -Raw), $payload) | Should -BeTrue
        $payload | Add-Member -NotePropertyMembers @{ ErrorData = @{ ErrorCode = $null }; ErrorMessage = ' ' }
        $payload.data = @()
        $payload.total = '2.5'
        $payload.hasNext = 'yes'
        $empty = Get-PurviewMcasAppConnector
        $empty.Connectors.Count | Should -Be 0
        $empty.Total | Should -BeNullOrEmpty
        $empty.HasNext | Should -BeNullOrEmpty
    }
}

Describe 'Graph proxy paging for <Command>' -ForEach @(
    @{ Command = 'Get-PurviewSubscribedSku'; Resource = 'v1.0/subscribedSkus'; Profile = 'Home'; Options = @{}; Query = '' }
    @{ Command = 'Get-PurviewDirectoryRole'; Resource = 'v1.0/directoryRoles'; Profile = 'Permissions'; Options = @{}; Query = '' }
    @{ Command = 'Get-PurviewConditionalAccessPolicy'; Resource = 'beta/identity/conditionalAccess/policies'; Profile = 'Permissions'; Options = @{}; Query = '' }
    @{ Command = 'Get-PurviewServiceAnnouncementMessage'; Resource = 'v1.0/admin/serviceAnnouncement/messages'; Profile = 'Home'; Options = @{ Top = 10; MaxPages = 2 }; Query = '?$top=10' }
) {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{ Profile = $Page; Tenant = $TenantId } } -ModuleName PurviewInternals
        $token = '?$skiptoken=A%2Bb%3D'
        $next = "https://graph.microsoft.com/$Resource$token"
        $first = [pscustomobject]@{ value = @([pscustomobject]@{ id = 'first' }); '@odata.nextLink' = $next }
        $second = [pscustomobject]@{ value = @([pscustomobject]@{ id = 'second' }) }
        Mock Invoke-PurviewProxyRequest {
            if ($GraphContinuation) { return $second }
            return $first
        } -ModuleName PurviewInternals
    }

    It 'uses the registered GET and retains the tenant, headers and opaque query on continuation' {
        $expectedUri = "https://purview.microsoft.com/apiproxy/msgraph/$Resource$token"
        $result = @(& $Command -TenantId 'requested' @Options)
        $result.Id | Should -Be @('first', 'second')
        [object]::ReferenceEquals($result[1].Raw, $second.value[0]) | Should -BeTrue
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Path -ceq "/msgraph/$Resource$Query" -and $Method -eq 'Get' -and
            $Headers.Profile -eq $Profile -and $TenantId -eq 'requested' -and $Headers.Tenant -eq $TenantId
        }
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $GraphContinuation -and $Uri -ceq $expectedUri -and $Method -eq 'Get' -and
            $Headers.Profile -eq $Profile -and $TenantId -eq 'requested' -and $Headers.Tenant -eq $TenantId
        }
        $raw = @(& $Command -Raw -TenantId 'requested' @Options)
        [object]::ReferenceEquals($raw[0], $first.value[0]) | Should -BeTrue
        [object]::ReferenceEquals($raw[1], $second.value[0]) | Should -BeTrue
    }

    It 'rejects cross-host, wrong-version, wrong-collection and non-string links before dispatch' {
        $wrongVersion = if ($Resource.StartsWith('beta')) { $Resource.Replace('beta', 'v1.0') } else { $Resource.Replace('v1.0', 'beta') }
        foreach ($link in @(
            "https://graph.microsoft.com.invalid/$Resource$token"
            "https://graph.microsoft.com/$wrongVersion$token"
            "https://graph.microsoft.com/v1.0/users$token"
            @{ invalid = 'link' }
        )) {
            $first.'@odata.nextLink' = $link
            { & $Command -TenantId 'requested' -Raw @Options } | Should -Throw '*Invalid Purview Graph continuation*'
        }
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 0 -Exactly -ParameterFilter { $GraphContinuation }
    }

    It 'detects cycles across Graph and proxy aliases even at the page boundary' {
        $second | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue "https://purview.microsoft.com/apiproxy/msgraph/$Resource$token"
        { & $Command -TenantId 'requested' @Options } | Should -Throw '*repeated a link*'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter { $GraphContinuation }
    }

    It 'rejects <Kind> on either page without returning any records' -ForEach @(
        @{ Kind = 'null error'; Metadata = @{ error = $null } }
        @{ Kind = 'error'; Metadata = @{ error = @{ code = 'Denied' } } }
        @{ Kind = 'ErrorData'; Metadata = @{ ErrorData = @{ ErrorCode = 403 } } }
        @{ Kind = 'ErrorMessage'; Metadata = @{ ErrorMessage = 'Denied' } }
    ) {
        $observed = [System.Collections.Generic.List[object]]::new()
        $second | Add-Member -NotePropertyMembers $Metadata
        { & $Command -TenantId 'requested' @Options | ForEach-Object { $observed.Add($_) } } | Should -Throw '*error metadata*'
        { & $Command -TenantId 'requested' -Raw @Options | ForEach-Object { $observed.Add($_) } } | Should -Throw '*error metadata*'
        $first | Add-Member -NotePropertyMembers $Metadata
        { & $Command -TenantId 'requested' @Options } | Should -Throw '*error metadata*'
        { & $Command -TenantId 'requested' -Raw @Options } | Should -Throw '*error metadata*'
        $observed.Count | Should -Be 0
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter { $GraphContinuation }
    }

    It 'rejects malformed pages without emitting partial records' {
        $observed = [System.Collections.Generic.List[object]]::new()
        $second.value = @('bad')
        { & $Command -TenantId 'requested' @Options | ForEach-Object { $observed.Add($_) } } | Should -Throw '*Expected objects*'
        $observed.Count | Should -Be 0
        $first.value = 'bad'
        { & $Command -TenantId 'requested' @Options } | Should -Throw "*Expected an array in 'value'*"
    }
}

Describe 'Graph record projections and local filters' {
    BeforeEach {
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = 'connected' } } -ModuleName PurviewInternals
        $fixture = [pscustomobject]@{ value = @() }
        Mock Invoke-PurviewProxyRequest { $fixture } -ModuleName PurviewInternals
    }

    It 'converts SKU unit counts without rounding or accepting booleans' {
        $fixture.value = @(
            @{ id = 'one'; skuId = 's1'; skuPartNumber = 'ENTERPRISE'; capabilityStatus = 'Enabled'; consumedUnits = '0'; prepaidUnits = @{ enabled = '12' }; appliesTo = 'User' }
            @{ id = 'two'; skuPartNumber = 'OTHER'; consumedUnits = $true; prepaidUnits = @{ enabled = 2.5 } }
        )
        $sku = Get-PurviewSubscribedSku -SkuPartNumber 'Ent*'
        $sku.Id | Should -Be 'one'
        $sku.SkuId | Should -Be 's1'
        $sku.CapabilityStatus | Should -Be 'Enabled'
        $sku.AppliesTo | Should -Be 'User'
        $sku.ConsumedUnits | Should -BeOfType [int]
        $sku.ConsumedUnits | Should -Be 0
        $sku.PrepaidEnabledUnits | Should -Be 12
        $bad = Get-PurviewSubscribedSku -SkuPartNumber OTHER
        $bad.ConsumedUnits | Should -BeNullOrEmpty
        $bad.PrepaidEnabledUnits | Should -BeNullOrEmpty
        (Get-PurviewSubscribedSku -Raw -SkuPartNumber OTHER).consumedUnits | Should -BeTrue
    }

    It 'matches role names and keeps unprojected properties on raw records' {
        $fixture.value = @(
            @{ id = 'r1'; displayName = 'Audit Reader'; description = 'Read audits'; roleTemplateId = 'template'; extra = 1 }
            @{ id = 'r2'; displayName = 'Admin' }
        )
        $role = Get-PurviewDirectoryRole -DisplayName '*Reader'
        $role.Id | Should -Be 'r1'
        $role.Description | Should -Be 'Read audits'
        $role.RoleTemplateId | Should -Be 'template'
        $role.PSObject.Properties.Name | Should -Not -Contain 'extra'
        (Get-PurviewDirectoryRole -Raw -DisplayName '*Reader').extra | Should -Be 1
    }

    It 'combines policy filters and normalizes only valid timestamps' {
        $fixture.value = @(
            @{ id = 'a'; displayName = 'Pilot'; state = 'enabledForReportingButNotEnforced'; createdDateTime = '2026-01-01T10:00:00+02:00'; modifiedDateTime = '10:00' }
            @{ id = 'b'; displayName = 'Pilot'; state = 'disabled'; createdDateTime = 1; modifiedDateTime = '2026-03-01' }
            @{ id = 'c'; displayName = 'Other'; state = 'disabled' }
        )
        $report = Get-PurviewConditionalAccessPolicy -State enabledForReportingButNotEnforced
        $report.Id | Should -Be 'a'
        $report.CreatedDateTime.Kind | Should -Be 'Utc'
        $report.CreatedDateTime.Hour | Should -Be 8
        $report.ModifiedDateTime | Should -BeNullOrEmpty
        $policy = Get-PurviewConditionalAccessPolicy -DisplayName 'Pi*' -State disabled
        $policy.Id | Should -Be 'b'
        $policy.CreatedDateTime | Should -BeNullOrEmpty
        $policy.ModifiedDateTime | Should -BeOfType [datetime]
        { Get-PurviewConditionalAccessPolicy -State invalid } | Should -Throw
    }

    It 'defaults to one page of 50 messages and stops at the requested page count' {
        Mock Invoke-PurviewProxyRequest {
            $number = if ($GraphContinuation) { 2 } else { 1 }
            [pscustomobject]@{
                value = @(@{ id = "m$number" })
                '@odata.nextLink' = "https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages?page=$($number + 1)"
            }
        } -ModuleName PurviewInternals
        (Get-PurviewServiceAnnouncementMessage).Id | Should -Be 'm1'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Path -ceq '/msgraph/v1.0/admin/serviceAnnouncement/messages?$top=50'
        }
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 0 -Exactly -ParameterFilter { $GraphContinuation }
        (Get-PurviewServiceAnnouncementMessage -MaxPages 2).Id | Should -Be @('m1', 'm2')
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter { $GraphContinuation }
    }

    It 'rejects a continuation that points back to the initial message query' {
        $fixture | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/messages?$top=12'
        { Get-PurviewServiceAnnouncementMessage -Top 12 -MaxPages 3 } | Should -Throw '*repeated a link*'
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 0 -Exactly -ParameterFilter { $GraphContinuation }
    }

    It 'rejects out-of-range message paging arguments before sending requests' {
        { Get-PurviewServiceAnnouncementMessage -Top 0 } | Should -Throw
        { Get-PurviewServiceAnnouncementMessage -Top 101 } | Should -Throw
        { Get-PurviewServiceAnnouncementMessage -MaxPages 0 } | Should -Throw
        { Get-PurviewServiceAnnouncementMessage -MaxPages 21 } | Should -Throw
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'preserves unknown major change flags and only selects explicit true values' {
        $fixture.value = @(
            @{ id = 'missing' }
            @{ id = 'null'; isMajorChange = $null }
            @{ id = 'invalid'; isMajorChange = 'yes' }
            @{ id = 'minor'; isMajorChange = 'false' }
            @{ id = 'major'; isMajorChange = $true }
        )
        $messages = @(Get-PurviewServiceAnnouncementMessage)
        $messages.Count | Should -Be 5
        foreach ($message in $messages[0..2]) {
            ($null -eq $message.IsMajorChange) | Should -BeTrue
        }
        $messages[3].IsMajorChange | Should -BeFalse
        $messages[4].IsMajorChange | Should -BeTrue
        (Get-PurviewServiceAnnouncementMessage -MajorChangeOnly).Id | Should -Be 'major'
        (Get-PurviewServiceAnnouncementMessage -MajorChangeOnly -Raw).id | Should -Be 'major'
    }

    It 'combines category, service membership and strict major change filtering' {
        $fixture.value = @(
            @{
                id = 'one'; title = 'Change'; category = 'update'; severity = 'normal'; services = @('Teams', 'Exchange Online')
                isMajorChange = 'true'; startDateTime = '2026-02-01'; lastModifiedDateTime = '2026-01-01T00:00:00Z'
                endDateTime = '2026-02-03'; actionRequiredByDateTime = '2026-02-02'
            }
            @{ id = 'two'; category = 'update'; services = @('Exchange Online'); isMajorChange = 'false' }
            @{ id = 'three'; category = 'plan'; services = @('Exchange Online'); isMajorChange = $true }
            @{ id = 'four'; category = 'update'; services = @('Teams'); isMajorChange = $true }
            @{
                id = 'five'; category = 'update'; services = @('Exchange Online'); isMajorChange = 1
                startDateTime = 7; lastModifiedDateTime = 'no'; endDateTime = '12:00'; actionRequiredByDateTime = $false
            }
        )
        $filters = @{ Category = 'update'; Service = 'Exchange*'; MajorChangeOnly = $true }
        $message = Get-PurviewServiceAnnouncementMessage @filters
        $message.Id | Should -Be 'one'
        $message.IsMajorChange | Should -BeTrue
        $message.Title | Should -Be 'Change'
        $message.Severity | Should -Be 'normal'
        $message.Services | Should -Be @('Teams', 'Exchange Online')
        (Get-PurviewServiceAnnouncementMessage @filters -Raw).id | Should -Be 'one'
        $bad = (Get-PurviewServiceAnnouncementMessage)[4]
        $bad.IsMajorChange | Should -BeNullOrEmpty
        foreach ($field in 'StartDateTime', 'LastModifiedDateTime', 'EndDateTime', 'ActionRequiredByDateTime') {
            $message.$field | Should -BeOfType [datetime]
            $bad.$field | Should -BeNullOrEmpty
        }
    }
}
