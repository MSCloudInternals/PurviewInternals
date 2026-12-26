Describe 'Control characters in Purview response strings' {
    It 'rejects trailing NULs before parsing either boolean value, integers or timestamps' {
        InModuleScope PurviewInternals {
            $values = ConvertFrom-Json '{"on":"true\u0000","off":"false\u0000","count":"5\u0000","date":"2026-01-01T00:00:00Z\u0000"}'
            $null -eq (ConvertFrom-PurviewBooleanValue $values.on) | Should -BeTrue
            $null -eq (ConvertFrom-PurviewBooleanValue $values.off) | Should -BeTrue
            $null -eq (ConvertFrom-PurviewIntegerValue $values.count) | Should -BeTrue
            $null -eq (ConvertFrom-PurviewDateTimeValue $values.date) | Should -BeTrue
        }
    }

    It 'rejects control characters before trimming but accepts ordinary spaces' {
        InModuleScope PurviewInternals {
            $null -eq (ConvertFrom-PurviewBooleanValue "`ttrue") | Should -BeTrue
            $null -eq (ConvertFrom-PurviewIntegerValue "5`n") | Should -BeTrue
            $null -eq (ConvertFrom-PurviewDateTimeValue "2026-01-01`t13:37") | Should -BeTrue
            ConvertFrom-PurviewBooleanValue ' false ' | Should -BeFalse
            ConvertFrom-PurviewIntegerValue ' 5 ' | Should -Be 5
            (ConvertFrom-PurviewDateTimeValue ' 2026-01-01 ').Kind | Should -Be 'Utc'
        }
    }
}

Describe 'Safe conversion of Purview response fields' {
    BeforeEach {
        $fixture = @{}
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals
        Mock Get-PurviewPortalRequestHeader { @{} } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute { $fixture[$Name] } -ModuleName PurviewInternals
    }

    It 'requires an explicit true value for cached roles and capability checks' {
        Mock Invoke-PurviewPortalRequest { [pscustomobject]@{ cachedRoles = $fixture.Roles } } -ModuleName PurviewInternals
        foreach ($flag in 'yes', 1, @($true), '', $null, 'false') {
            $fixture.Roles = [pscustomobject]@{ Reviewer = $flag }
            $fixture.TestCommunicationComplianceCapability = [pscustomobject]@{ CBACCheckResult = $flag; CheckAll = $flag }
            (Get-PurviewCachedRole -Name Reviewer).Present | Should -BeFalse
            $check = Test-PurviewCommunicationComplianceCapability
            $check.CheckResult | Should -BeFalse
            $check.CheckAll | Should -BeFalse
        }
        $fixture.Roles.Reviewer = 'true'
        (Get-PurviewCachedRole -Name Reviewer).Present | Should -BeTrue
    }

    It 'validates catalog counts and approximation flags for both search and overview' {
        Mock Invoke-PurviewServiceRequest { $fixture.GetPurviewCatalogOverview } -ModuleName PurviewInternals
        foreach ($badCount in 'abc', @(5), 999999999999, 1.5) {
            $fixture.GetPurviewCatalogOverview = [pscustomobject]@{
                '@search.count' = $badCount
                '@search.count.approximate' = @($true)
                value = @()
            }
            foreach ($result in (Get-PurviewCatalogOverview), (Search-PurviewCatalog -Keyword 'sample')) {
                $null -eq $result.TotalCount | Should -BeTrue
                $result.CountApproximate | Should -BeFalse
            }
        }
        $fixture.GetPurviewCatalogOverview.'@search.count' = '0'
        (Get-PurviewCatalogOverview).TotalCount | Should -BeOfType ([int])
    }

    It 'keeps unknown catalog searchability distinct from false' {
        $fixture.GetPurviewCatalogTypeDefinition = [pscustomobject]@{
            entityDefs = @([pscustomobject]@{ searchable = 1 }, [pscustomobject]@{ searchable = 'false' })
        }
        $types = Get-PurviewCatalogTypeDefinition -TypeCategory Entity
        $null -eq $types[0].Searchable | Should -BeTrue
        $types[1].Searchable | Should -BeFalse
    }

    It 'requires valid licensing, service and storage flags for connector readiness' {
        Mock Invoke-PurviewProxyRequest {
            if ($Path -like '*ProvisioningInfo*') {
                return [pscustomobject]@{ Results = [pscustomobject]@{ CanUseConnectorService = 'false'; HasStorageAccount = 1 } }
            }
            if ($Path -like '*hasValidLicense*') { return [pscustomobject]@{ Results = @($true) } }
            [pscustomobject]@{ License = 'E5'; Results = @() }
        } -ModuleName PurviewInternals
        $status = Get-PurviewDataConnectorStatus -TenantName 'Example'
        $status.HasValidLicense | Should -BeFalse
        $status.CanUseConnectorService | Should -BeFalse
        $status.HasStorageAccount | Should -BeFalse
        $status.IsReady | Should -BeFalse
    }

    It 'retains the device report error for a malformed required count' {
        $fixture.GetPurviewDeviceUpdatedCountLast1Day = [pscustomobject]@{ Count = 'abc' }
        { Get-PurviewDeviceHealth } | Should -Throw -ErrorId 'PurviewDeviceHealthInvalidCount*'
    }

    It 'does not describe an unknown aggregation state as enabled or disabled' {
        Mock Get-PurviewPolicyConfigState {
            @{ Record = @{ IsUserBaseDlpAlertAggregationEnabled = 'yes'; AggregationTimeWindowForDlpAlerts = @(5) } }
        } -ModuleName PurviewInternals
        $setting = Get-PurviewDlpAlertAggregationSetting
        $null -eq $setting.Enabled | Should -BeTrue
        $setting.Description | Should -BeNullOrEmpty
        $null -eq $setting.AggregationWindowMinutes | Should -BeTrue
    }

    It 'uses the default aggregation window instead of sending a rounded or invalid value' {
        Mock Get-PurviewDlpAlertAggregationSetting {
            [pscustomobject]@{ Enabled = $true; AggregationWindowMinutes = $fixture.Window }
        } -ModuleName PurviewInternals
        Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals
        foreach ($badWindow in 'abc', @(5), 999999999999, 1.5) {
            $fixture.Window = $badWindow
            Set-PurviewDlpAlertAggregationSetting -Enabled $true -Confirm:$false
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 4 -ParameterFilter {
            $Parameters.AggregationTimeWindowForDlpAlerts -ceq '15'
        }
    }

    It 'rejects partial, invalid and array dates in workflows and Activity Explorer records' {
        Mock Invoke-PurviewPageRequest { $fixture.Page } -ModuleName PurviewInternals
        $dates = '13:37', '12.5', 'not-a-date', @('2026-01-01'), '2026-01-01T11:00:00+01:00'
        $fixture.GetPurviewDlpPowerAutomateWorkflow = [pscustomobject]@{
            value = @(foreach ($date in $dates) {
                [pscustomobject]@{ properties = [pscustomobject]@{ createdTime = $date; lastModifiedTime = $date } }
            })
        }
        $fixture.Page = [pscustomobject]@{
            LastPage = $true
            ResultData = @(foreach ($date in $dates) {
                [pscustomobject]@{ Happened = $date; JitTriggered = @($true) }
            })
        }
        $flows = Get-PurviewDlpPowerAutomateWorkflow
        $events = Search-PurviewActivityExplorer -TenantId 'example'
        foreach ($index in 0..3) {
            $null -eq $flows[$index].CreatedTime | Should -BeTrue
            $null -eq $flows[$index].LastModifiedTime | Should -BeTrue
            $null -eq $events[$index].Happened | Should -BeTrue
            $events[$index].JitTriggered | Should -BeFalse
        }
        foreach ($date in $flows[4].CreatedTime, $flows[4].LastModifiedTime, $events[4].Happened) {
            $date.Kind | Should -Be 'Utc'
            $date.Hour | Should -Be 10
        }
    }

    It 'does not classify unknown just-in-time flags as enabled or disabled' {
        $record = [pscustomobject]@{
            Identity = 'Jit'
            EndpointDlpLocation = @('All')
            Enabled = 'yes'
            EndpointConfig = '{"IsJitCustomNotificationEnabled":[true]}'
        }
        $fixture.GetPurviewEndpointDlpJustInTimeProtection = [pscustomobject]@{ ResultData = @($record) }
        $setting = Get-PurviewEndpointDlpJustInTimeProtectionSetting
        $setting.Status | Should -BeExactly 'Unknown'
        $null -eq $setting.Enabled | Should -BeTrue
        $null -eq $setting.CustomNotificationEnabled | Should -BeTrue
        $record.Enabled = 'false'
        (Get-PurviewEndpointDlpJustInTimeProtectionSetting).Status | Should -BeExactly 'Disabled'
    }

    It 'uses parsed diagnostics flags for descriptions and does not skip a disable on an unknown read' {
        Mock Invoke-PurviewPageRequest {
            if ($Method -eq 'Post') { return [pscustomobject]@{ isEnabled = 'false' } }
            [pscustomobject]@{ isEnabled = @($true) }
        } -ModuleName PurviewInternals
        $before = Get-PurviewEndpointDlpOnDemandDiagnosticsSetting
        $null -eq $before.Enabled | Should -BeTrue
        $before.Description | Should -BeNullOrEmpty
        $after = Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $false -PassThru -Confirm:$false
        $after.Enabled | Should -BeFalse
        $after.Description | Should -Match 'is disabled'
        Should -Invoke Invoke-PurviewPageRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter { $Method -eq 'Post' }
    }

    It 'validates Insider Risk flags, aliases and machine counts' {
        $fixture.GetPurviewInsiderRiskMcasEnabled = [pscustomobject]@{ value = 'false' }
        $fixture.GetPurviewInsiderRiskTenantStatus = [pscustomobject]@{
            isComplianceOnboarded = 1
            isMdatpOnboarded = @($true)
            complianceAlertsSharing = 'yes'
            supportedMachinesCount = 1.5
            totalMachinesCount = '42'
        }
        $cloud = Get-PurviewInsiderRiskCloudAppStatus -TenantId 'example'
        $cloud.IsEnabled | Should -BeFalse
        $cloud.IsMcasEnabled | Should -BeFalse
        $cloud.IsDefenderForCloudAppsEnabled | Should -BeFalse
        $status = Get-PurviewInsiderRiskTenantStatus -TenantId 'example'
        $status.IsComplianceOnboarded | Should -BeFalse
        $status.IsMdatpOnboarded | Should -BeFalse
        $status.IsComplianceAlertsSharing | Should -BeFalse
        $null -eq $status.SupportedMachineCount | Should -BeTrue
        $status.TotalMachineCount | Should -Be 42
    }

    It 'rejects invalid indicator limits with the response error recognized by MCP' {
        foreach ($field in 'overallDefLimit', 'maxDefLimitPerIndicator') {
            foreach ($invalid in 'abc', @(1, 2), 1e300, 1.5) {
                $fixture.GetPurviewInsiderRiskIndicatorLimit = [pscustomobject]@{ variantLimits = [pscustomobject]@{ $field = $invalid } }
                { Get-PurviewInsiderRiskIndicatorLimit -TenantId 'example' } |
                    Should -Throw -ErrorId 'PurviewInsiderRiskIndicatorLimitResponseInvalid*'
            }
        }
        $fixture.GetPurviewInsiderRiskIndicatorLimit = [pscustomobject]@{ variantLimits = [pscustomobject]@{ overallDefLimit = '12' } }
        $limits = Get-PurviewInsiderRiskIndicatorLimit -TenantId 'example'
        $limits.VariantOverallLimit | Should -Be 12
        $null -eq $limits.VariantPerIndicatorLimit | Should -BeTrue
    }

    It 'does not enable voicemail journaling for a malformed transport flag' {
        Mock Invoke-PurviewAdminApiCommand {
            if ($CmdletName -eq 'Get-JournalRule') { return [pscustomobject]@{ value = @() } }
            [pscustomobject]@{ value = @([pscustomobject]@{ VoicemailJournalingEnabled = 'yes' }) }
        } -ModuleName PurviewInternals
        (Get-PurviewJournalRule).VoicemailJournalingEnabled | Should -BeFalse
    }

    It 'returns only retention label policies with confirmed non-default rules' {
        $fixture.GetRetentionLabelPolicy = [pscustomobject]@{
            ResultData = @(foreach ($flag in 'false', 1, 'yes', @($true), 'true') {
                [pscustomobject]@{ HasRules = $flag; RetentionRuleTypes = @('Label') }
            })
        }
        $policies = @(Get-PurviewRetentionLabelPolicy)
        $policies | Should -HaveCount 1
        $policies[0].HasRules | Should -BeExactly 'true'
    }

    It 'does not infer classifier flags from truthy strings or malformed model details' {
        $fixture.GetTrainableClassifierMetadata = [pscustomobject]@{ id = 'A'; type = 'GlobalOOB'; isDeprecated = 'false' }
        $fixture.GetTrainableClassifierModel = [pscustomobject]@{ CategoryId = 'A'; IsPublished = 1; IsOOB = @($true) }
        $classifier = Get-PurviewTrainableClassifier -Detailed
        $classifier.IsDeprecated | Should -BeFalse
        $classifier.IsPublished | Should -BeFalse
        $classifier.IsMicrosoftProvided | Should -BeFalse
    }
}
