# All executable names and projected fields are fixed by this catalog.
$operations = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
@{
    list_sensitivity_labels                = 'Get-PurviewSensitivityLabel'
    list_sensitivity_label_policies        = 'Get-PurviewSensitivityLabelPolicy'
    list_auto_sensitivity_label_policies   = 'Get-PurviewAutoSensitivityLabelPolicy'
    list_auto_sensitivity_label_rules      = 'Get-PurviewAutoSensitivityLabelRule'
    list_retention_labels                  = 'Get-PurviewRetentionLabel'
    list_retention_policies                = 'Get-PurviewRetentionPolicy'
    list_exchange_retention_policies       = 'Get-PurviewExchangeRetentionPolicy'
    list_exchange_retention_tags           = 'Get-PurviewExchangeRetentionTag'
    list_journal_rules                     = 'Get-PurviewJournalRule'
    list_management_roles                  = 'Get-PurviewManagementRole'
    list_retention_label_policies          = 'Get-PurviewRetentionLabelPolicy'
    list_retention_rules                   = 'Get-PurviewRetentionRule'
    list_app_retention_policies            = 'Get-PurviewAppRetentionPolicy'
    list_app_retention_rules               = 'Get-PurviewAppRetentionRule'
    list_hold_compliance_policies          = 'Get-PurviewHoldCompliancePolicy'
    list_supervisory_review_policies       = 'Get-PurviewSupervisoryReviewPolicy'
    list_supervisory_review_rules          = 'Get-PurviewSupervisoryReviewRule'
    list_retention_events                  = 'Get-PurviewRetentionEvent'
    list_file_plan_departments             = 'Get-PurviewFilePlanPropertyDepartment'
    list_role_definitions                  = 'Get-PurviewRoleDefinition'
    list_file_plan_authorities             = 'Get-PurviewFilePlanPropertyAuthority'
    list_file_plan_categories              = 'Get-PurviewFilePlanPropertyCategory'
    list_file_plan_citations               = 'Get-PurviewFilePlanPropertyCitation'
    list_file_plan_reference_ids           = 'Get-PurviewFilePlanPropertyReferenceId'
    list_file_plan_subcategories           = 'Get-PurviewFilePlanPropertySubCategory'
    list_communication_compliance_notice_templates = 'Get-PurviewCommunicationComplianceNoticeTemplate'
    list_protection_compliance_policies    = 'Get-PurviewProtectionCompliancePolicy'
    list_insider_risk_tags                 = 'Get-PurviewInsiderRiskTag'
    get_device_health                      = 'Get-PurviewDeviceHealth'
    list_entra_roles                       = 'Get-PurviewEntraRole'
    list_role_groups                       = 'Get-PurviewRoleGroup'
    list_dlp_keyword_dictionaries          = 'Get-PurviewDlpKeywordDictionary'
    list_dlp_policies                      = 'Get-PurviewDlpCompliancePolicy'
    list_dlp_rules                         = 'Get-PurviewDlpComplianceRule'
    list_sensitive_information_types        = 'Get-PurviewDlpSensitiveInformationType'
    list_alert_policies                    = 'Get-PurviewAlertPolicy'
    list_adaptive_scopes                   = 'Get-PurviewAdaptiveScope'
    list_insider_risk_policies             = 'Get-PurviewInsiderRiskPolicy'
    list_insider_risk_indicator_profiles   = 'Get-PurviewInsiderRiskIndicatorProfile'
    list_information_barrier_policies      = 'Get-PurviewInformationBarrierPolicy'
    list_information_barrier_segments      = 'Get-PurviewInformationBarrierSegment'
    list_trainable_classifiers             = 'Get-PurviewTrainableClassifier'
    list_communication_compliance_policies = 'Get-PurviewCommunicationCompliancePolicy'
    list_ediscovery_cases                  = 'Get-PurviewEDiscoveryCase'
    list_audit_log_retention_policies       = 'Get-PurviewAuditLogRetentionPolicy'
    list_compliance_searches               = 'Get-PurviewComplianceSearch'
    list_compliance_search_actions         = 'Get-PurviewComplianceSearchAction'
    list_compliance_cases                  = 'Get-PurviewComplianceCase'
    list_compliance_manager_assessments     = 'Get-PurviewComplianceManagerAssessment'
    list_compliance_manager_improvement_actions = 'Get-PurviewComplianceManagerImprovementAction'
    list_management_role_assignments       = 'Get-PurviewManagementRoleAssignment'
    list_role_assignment_policies          = 'Get-PurviewRoleAssignmentPolicy'
    list_case_hold_rules                   = 'Get-PurviewCaseHoldRule'
    list_devices                          = 'Get-PurviewDevice'
    list_compliance_manager_regulation_templates        = 'Get-PurviewComplianceManagerRegulationTemplate'
    list_dlp_edm_schemas                                = 'Get-PurviewDlpEdmSchema'
    get_transport_journaling_config                    = 'Get-PurviewTransportJournalingConfig'
    list_ediscovery_case_admins                         = 'Get-PurviewEDiscoveryCaseAdmin'
    get_insider_risk_activity_aggregates                = 'Get-PurviewInsiderRiskActivityAggregate'
    get_insider_risk_agent_risk_aggregates              = 'Get-PurviewInsiderRiskAgentRiskAggregate'
    get_insider_risk_indicator_limits                   = 'Get-PurviewInsiderRiskIndicatorLimit'
    list_ediscovery_role_mappings                       = 'Get-PurviewEDiscoveryRoleMapping'
    get_insider_risk_tenant_status                      = 'Get-PurviewInsiderRiskTenantStatus'
    get_communication_compliance_service_settings       = 'Get-PurviewCommunicationComplianceServiceSetting'
    search_activity_explorer               = 'Search-PurviewActivityExplorer'
    list_transport_rules                  = 'Get-PurviewTransportRule'
    list_accepted_domains                 = 'Get-PurviewAcceptedDomain'
    list_insider_risk_policy_scoring_defaults        = 'Get-PurviewInsiderRiskPolicyScoringDefault'
    get_insider_risk_onboarding_checklist            = 'Get-PurviewInsiderRiskOnboardingChecklist'
    get_data_security_overview                       = 'Get-PurviewDataSecurityOverview'
    list_inbound_connectors                          = 'Get-PurviewInboundConnector'
    list_outbound_connectors                         = 'Get-PurviewOutboundConnector'
    list_remote_domains                   = 'Get-PurviewRemoteDomain'
    list_device_tenant_policies           = 'Get-PurviewDeviceTenantPolicy'
    list_device_configuration_policies    = 'Get-PurviewDeviceConfigurationPolicy'
    list_communication_compliance_settings     = 'Get-PurviewCommunicationComplianceSetting'
    list_dlp_sit_rule_packages                 = 'Get-PurviewDlpSensitiveInformationTypeRulePackage'
    get_information_barrier_analytics_settings = 'Get-PurviewInformationBarrierAnalyticsSetting'
    get_compliance_manager_tenant_filters      = 'Get-PurviewComplianceManagerTenantFilter'
    get_insider_risk_settings                  = 'Get-PurviewInsiderRiskSetting'
    get_audit_overview                    = 'Get-PurviewAuditOverview'
    get_communication_compliance_overview = 'Get-PurviewCommunicationComplianceOverview'
    list_data_connectors                  = 'Get-PurviewDataConnector'
    list_subscribed_skus                  = 'Get-PurviewSubscribedSku'
    list_directory_roles                  = 'Get-PurviewDirectoryRole'
    list_service_announcement_messages    = 'Get-PurviewServiceAnnouncementMessage'
    list_conditional_access_policies      = 'Get-PurviewConditionalAccessPolicy'
    list_mcas_app_connectors              = 'Get-PurviewMcasAppConnector'
    list_administrative_units             = 'Get-PurviewAdministrativeUnit'
    get_ocr_settings                      = 'Get-PurviewOcrSetting'
    get_dlp_settings                      = 'Get-PurviewDlpSetting'
    get_records_management_settings       = 'Get-PurviewRecordsManagementSetting'
    get_dlp_alert_insights                 = 'Get-PurviewDlpAlertInsight'
    get_data_connector_status             = 'Get-PurviewDataConnectorStatus'
    get_organization_config               = 'Get-PurviewOrganizationConfig'
    get_admin_audit_log_config             = 'Get-PurviewAdminAuditLogConfig'
    get_audit_status                       = 'Get-PurviewAuditStatus'
    get_compliance_posture                 = 'Get-PurviewComplianceManagerOverview'
    get_tenant_context                     = 'Get-PurviewTenantContext'
    get_tenant_posture                     = 'Get-PurviewInformationProtectionTenantInfo'
}.GetEnumerator() | ForEach-Object { $operations.Add($_.Key, $_.Value) }

$filePlanLists = @('list_file_plan_authorities', 'list_file_plan_categories', 'list_file_plan_citations',
    'list_file_plan_reference_ids', 'list_file_plan_subcategories')
$graphLists = @('list_subscribed_skus', 'list_directory_roles', 'list_service_announcement_messages', 'list_conditional_access_policies')
$strictSummaries = @('get_audit_overview', 'get_communication_compliance_overview', 'get_ocr_settings', 'get_device_health',
    'get_transport_journaling_config', 'get_insider_risk_activity_aggregates', 'get_insider_risk_agent_risk_aggregates',
    'get_insider_risk_indicator_limits')
$metadataLists = $filePlanLists + $graphLists + @('list_ediscovery_case_admins', 'list_mcas_app_connectors', 'list_role_definitions', 'list_data_connectors',
    'list_administrative_units', 'list_communication_compliance_notice_templates', 'list_protection_compliance_policies', 'list_insider_risk_tags')
$validatedPageLists = $metadataLists + @('list_communication_compliance_settings', 'list_dlp_sit_rule_packages')
$ruleOperations = @('list_retention_rules', 'list_dlp_rules', 'list_auto_sensitivity_label_rules', 'list_app_retention_rules', 'list_supervisory_review_rules', 'list_case_hold_rules')

function Limit-Text {
    param($Value)
    if ($Value -is [guid]) { $Value = $Value.ToString() }
    if ($Value -isnot [string]) { return $null }
    if ($Value.Length -le 500) { return $Value }
    # Keep a UTF-16 surrogate pair intact when truncating.
    $length = if ([char]::IsHighSurrogate($Value[499])) { 499 } else { 500 }
    return $Value.Substring(0, $length)
}

function Select-BoundedText {
    param([object[]]$Candidates)
    foreach ($candidate in $Candidates) {
        $text = Limit-Text $candidate
        # JavaScript trim also treats U+FEFF as whitespace. Check the visible prefix.
        if ($text -match '[^\s\uFEFF]') { return $text }
    }
    return $null
}

function Limit-Count {
    param($Value)
    $maxCount = 9007199254740991L
    if ($Value -is [string]) {
        $integer = 0L
        if ([long]::TryParse($Value, [ref]$integer) -and $integer -ge 0 -and $integer -le $maxCount) {
            return $integer
        }
        return $null
    }
    if ($Value -isnot [ValueType] -or $Value -is [bool] -or $Value -is [char] -or
        $Value -is [datetime] -or $Value -is [guid] -or $Value -is [Enum]) { return $null }
    if ($Value -is [IntPtr]) { $Value = $Value.ToInt64() }
    if ($Value -is [UIntPtr]) { $Value = $Value.ToUInt64() }
    # Decimal fractions can round to whole numbers during conversion to double.
    if ($Value -is [decimal] -and [decimal]::Truncate($Value) -ne $Value) { return $null }
    $number = $Value -as [double]
    if ($null -ne $number -and [double]::IsFinite($number) -and $number -ge 0 -and
        $number -le $maxCount -and [math]::Truncate($number) -eq $number) {
        return [long]$number
    }
    return $null
}

function Limit-Number {
    param($Value)
    if ($Value -is [byte] -or $Value -is [sbyte] -or $Value -is [short] -or $Value -is [ushort] -or
        $Value -is [int] -or $Value -is [uint] -or $Value -is [long] -or $Value -is [ulong] -or
        $Value -is [single] -or $Value -is [double] -or $Value -is [decimal]) {
        $number = [double]$Value
        if ([double]::IsFinite($number)) { return $number }
    }
    return $null
}

function Get-CollectionFieldCount {
    param($Record, [string]$Field, [switch]$RequireArray)
    if ($null -eq $Record) { return $null }

    if (($Record -is [Collections.IDictionary] -and $Record.psbase.Contains($Field)) -or
        $null -ne $Record.PSObject.Properties[$Field]) {
        $collection = $Record.$Field
        if ($RequireArray -and $collection -isnot [array]) { return $null }
        if ($null -eq $collection -or $collection -is [Collections.IList]) {
            return Limit-Count (@($collection | Where-Object { $null -ne $_ }).Count)
        }
    }
    return $null
}

function Limit-Flag {
    param($Value)
    if ($Value -is [bool]) { return $Value }
    $flag = $false
    if ($Value -is [string] -and [bool]::TryParse($Value, [ref]$flag)) { return $flag }
    return $null
}

function Limit-Date {
    param($Value)
    if ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Unspecified) {
        $Value = [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc)
    }
    if ($Value -is [datetime] -or $Value -is [datetimeoffset]) {
        return $Value.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
    }
    $date = [datetimeoffset]::MinValue
    if ($Value -is [string] -and [datetimeoffset]::TryParse($Value, [cultureinfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$date)) {
        return $date.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
    }
    return $null
}

function Get-EntraMemberCount {
    param($Members)

    if ($null -eq $Members) { return 0 }
    if ($Members -isnot [Collections.IList]) { throw 'invalid_response' }
    $count = 0
    foreach ($member in $Members) {
        if ($null -eq $member) { continue }
        if ($member -isnot [Collections.IDictionary] -and
            $member.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
        $count++
    }
    return $count
}

function ConvertTo-EntraRoleSummary {
    param($Record)

    $raw = $Record.Raw
    if ($null -ne $raw) {
        if ($raw -isnot [Collections.IDictionary] -and
            $raw.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
        # The getter casts metadata to strings. Project from the original values to preserve type checks.
        $id = Limit-Text $raw.Id
        $displayName = Limit-Text $raw.Name
        $templateId = $raw.TemplateId
        if ($templateId -is [string] -and -not [string]::IsNullOrWhiteSpace($templateId)) {
            $templateId = $templateId.Trim()
        }
        $templateId = Limit-Text $templateId
        $description = Limit-Text $raw.Description
        $memberCount = Get-EntraMemberCount $raw.Users
        $isAssigned = $memberCount -gt 0
    } else {
        $id = Limit-Text $Record.Id
        $displayName = Limit-Text $Record.DisplayName
        $templateId = Limit-Text $Record.TemplateId
        $description = Limit-Text $Record.Description
        $memberCount = Limit-Count $Record.MemberCount
        $isAssigned = Limit-Flag $Record.IsAssigned
        if (($null -ne $Record.MemberCount -and $null -eq $memberCount) -or
            ($null -ne $Record.IsAssigned -and $null -eq $isAssigned)) { throw 'invalid_response' }
        if ($null -ne $Record.Members) {
            $count = Get-EntraMemberCount $Record.Members
            if ($null -ne $memberCount -and $memberCount -ne $count) { throw 'invalid_response' }
            $memberCount = $count
        }
        if ($null -ne $memberCount) {
            $assigned = $memberCount -gt 0
            if ($null -ne $isAssigned -and $isAssigned -ne $assigned) { throw 'invalid_response' }
            $isAssigned = $assigned
        }
    }
    if ($null -eq (Select-BoundedText @($id, $displayName, $templateId))) { throw 'invalid_response' }

    return @{
        id = $id
        displayName = $displayName
        templateId = $templateId
        isAssigned = $isAssigned
        memberCount = $memberCount
        description = $description
    }
}

function Test-ResponseField {
    param($Record, [string]$Field)

    return ($Record -is [Collections.IDictionary] -and $Record.psbase.Contains($Field)) -or
        $null -ne $Record.PSObject.Properties[$Field]
}

function Assert-ResponseObject {
    param($Value)

    if ($Value -isnot [Collections.IDictionary] -and
        $Value.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
}

function Assert-SuccessfulResponse {
    param($Record)

    Assert-ResponseObject $Record
    $status = $Record.ResultStatus
    if ((Test-ResponseField $Record 'error') -or
        ($null -ne $status -and ($status -isnot [string] -or $status.Trim() -notin @('', 'Success', 'OK'))) -or
        -not [string]::IsNullOrWhiteSpace($Record.ErrorMessage) -or
        -not [string]::IsNullOrWhiteSpace($Record.ErrorData.ErrorMessage)) { throw 'invalid_response' }
}

function Assert-StrictResponse {
    param($Record)

    Assert-SuccessfulResponse $Record
    # A successful HTTP request may still carry an application failure.
    $code = $Record.ResultCode
    if ($code -is [int] -or $code -is [long]) {
        if ($code -lt 200 -or $code -gt 299) { throw 'invalid_response' }
    } elseif ($null -ne $code -and
        ($code -isnot [string] -or $code -inotmatch '\A(?:OK|Success|NoContent|200|204)\z')) {
        throw 'invalid_response'
    }
    foreach ($field in $Record.PSObject.Properties) {
        # ErrorData can carry a code without a message. Ignore only empty templates.
        if ($field.Name -match '^(?:Error|InnerError)' -and
            (& $module { param($Value) Test-PurviewComplianceAdminErrorData -Value $Value } $field.Value)) {
            throw 'invalid_response'
        }
    }
}

function Resolve-AdminRead {
    param($Wire)

    # Both Admin getters preserve root arrays and validate JSON member names even with -Raw.
    $rows = $Wire
    if ($Wire -isnot [array]) {
        Assert-StrictResponse $Wire
        if (Test-ResponseField $Wire 'ResultData') { throw 'invalid_response' }
        if (Test-ResponseField $Wire 'value') {
            $rows = $Wire.value
            if ($rows -isnot [array]) { throw 'invalid_response' }
        } else {
            $rows = @($Wire)
        }
    }
    foreach ($row in $rows) {
        Assert-StrictResponse $row
        if ((Test-ResponseField $row 'value') -or (Test-ResponseField $row 'ResultData')) { throw 'invalid_response' }
    }
    return ,$rows
}

function Get-RequiredCount {
    param($Value)

    if ($null -eq (Limit-Number $Value)) { throw 'invalid_response' }
    $count = Limit-Count $Value
    if ($null -eq $count) { throw 'invalid_response' }
    return $count
}

# Do not accept numeric strings or integral floating-point values from JSON.
function Get-JsonCount {
    param($Value, [switch]$Required)

    if ($null -eq $Value -and -not $Required) { return $null }
    if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -lt 0 -or $Value -gt 9007199254740991L) {
        throw 'invalid_response'
    }
    return $Value
}

function Get-ConnectorScalar {
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [string]) {
        # Treat BOM padding like JavaScript trim when checking for encoded arrays.
        if ($Value -match '\A[\s\uFEFF]*\[') {
            $json = $Value.Replace([char]0xFEFF, [char]' ')
            if (Test-Json -Json $json -ErrorAction SilentlyContinue) { throw 'invalid_response' }
        }
        $text = Select-BoundedText (,$Value)
        if ($null -eq $text) { throw 'invalid_response' }
        return $text
    }
    if ($Value -is [bool]) { return $Value }
    if (($Value -is [int] -or $Value -is [long]) -and $Value -ge -9007199254740991L -and $Value -le 9007199254740991L) {
        return $Value
    }
    throw 'invalid_response'
}

function Get-RecordSetting {
    param($Response, [switch]$Inverted)

    Assert-ResponseObject $Response
    $value = Limit-Flag $Response.value
    if ($null -eq $value) { throw 'invalid_response' }
    return $value -xor $Inverted.IsPresent
}

function Get-ReportTime {
    param($Value)

    if ($null -eq $Value) { return $null }
    # Require the original ISO text. Limit-Date checks the calendar and converts to UTC.
    if ($Value -isnot [string] -or $Value -cnotmatch
        '\A\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,7})?(?:Z|[+-](?:(?:0\d|1[0-3]):[0-5]\d|14:00))?\z') {
        throw 'invalid_response'
    }
    $time = Limit-Date $Value
    if ($null -eq $time) { throw 'invalid_response' }
    return $time
}

function ConvertTo-AlertInsightSummary {
    param($Record)

    $report = $Record.Raw.ResultData
    if ($report -is [array]) {
        if ($report.Length -gt 1) { throw 'invalid_response' }
        # An empty ResultData array represents a report with no activity.
        if ($report.Length -eq 0) { $report = @{} } else { $report = $report[0] }
    }
    Assert-ResponseObject $report
    # Measure-Object can coerce an invalid alert count or hide it in a valid total.
    $policies = $report.Policies ?? @()
    if ($policies -isnot [array]) { throw 'invalid_response' }
    $total = 0L
    $rules = 0L
    foreach ($policy in $policies) {
        Assert-ResponseObject $policy
        $total += Get-RequiredCount $policy.AlertsGenerated
        if ($null -ne $policy.Rules) {
            if ($policy.Rules -isnot [array]) { throw 'invalid_response' }
            foreach ($rule in $policy.Rules) {
                if ($null -eq $rule) { continue }
                Assert-ResponseObject $rule
                $rules++
            }
        }
    }
    if ((Get-RequiredCount $Record.PolicyCount) -ne $policies.Length -or
        (Get-RequiredCount $Record.RuleCount) -ne $rules -or
        (Get-RequiredCount $Record.TotalAlertsGenerated) -ne $total) { throw 'invalid_response' }
    return @{
        startTime = Get-ReportTime $report.StartTime
        endTime = Get-ReportTime $report.EndTime
        policyCount = $policies.Length
        ruleCount = $rules
        totalAlertsGenerated = $total
    }
}

function Get-ConnectorFlag {
    param($Record, [string]$Field)

    if (-not (Test-ResponseField $Record $Field)) { return $false }
    if ($Record.$Field -isnot [bool]) { throw 'invalid_response' }
    return $Record.$Field
}

function ConvertTo-ConnectorSummary {
    param($Record)

    $raw = $Record.Raw
    foreach ($key in 'TenantLicense', 'Provisioning', 'License', 'Jobs') { Assert-ResponseObject $raw.$key }
    if ((Test-ResponseField $raw.TenantLicense 'License') -and $raw.TenantLicense.License -isnot [string]) {
        throw 'invalid_response'
    }
    $provisioning = @{}
    if (Test-ResponseField $raw.Provisioning 'Results') {
        $provisioning = $raw.Provisioning.Results
        Assert-ResponseObject $provisioning
    }
    if (Test-ResponseField $raw.Jobs 'Results') {
        if ($raw.Jobs.Results -isnot [array]) { throw 'invalid_response' }
        foreach ($job in $raw.Jobs.Results) { Assert-ResponseObject $job }
    }
    $names = $provisioning.AlreadyInUseJobNames
    if ($null -ne $names) { Assert-ResponseObject $names }
    $licensed = Get-ConnectorFlag $raw.License 'Results'
    $canUse = Get-ConnectorFlag $provisioning 'CanUseConnectorService'
    $storage = Get-ConnectorFlag $provisioning 'HasStorageAccount'
    return @{
        hasValidLicense = $licensed
        canUseConnectorService = $canUse
        hasStorageAccount = $storage
        isReady = $licensed -and $canUse -and $storage
        inUseJobCount = Get-RequiredCount $Record.InUseJobCount
    }
}

function Get-DlpGroupCount {
    param($Config, [string]$Field, $Count)

    # PSWS rows can be objects or JSON object strings. The fallback format stores
    # applications as a list and the other collections in a groups envelope.
    $groups = $Config."${Field}Psws"
    if ($null -ne $groups -and $groups -isnot [array]) { throw 'invalid_response' }
    $usePsws = $groups.Length -gt 0
    try {
        if (-not $usePsws) {
            $groups = $Config.$Field
            if ($null -eq $groups -or ($groups -is [string] -and [string]::IsNullOrWhiteSpace($groups))) {
                $groups = @()
            } else {
                if ($groups -is [string]) {
                    $groups = ConvertFrom-Json -InputObject $groups -NoEnumerate -DateKind String
                }
                if ($Field -ne 'DlpAppGroups') {
                    Assert-ResponseObject $groups
                    $groups = $groups.groups
                }
            }
        }
        if ($groups -isnot [array]) { throw 'invalid_response' }
        foreach ($group in $groups) {
            if ($usePsws -and $group -is [string]) {
                $group = ConvertFrom-Json -InputObject $group -NoEnumerate -DateKind String
            }
            Assert-ResponseObject $group
        }
    } catch { throw 'invalid_response' }
    if ((Get-RequiredCount $Count) -ne $groups.Length) { throw 'invalid_response' }
    return $groups.Length
}

function Get-SummaryText {
    param($Value, [switch]$Required)

    if ($null -ne $Value -and $Value -isnot [string] -and $Value -isnot [guid]) { throw 'invalid_response' }
    if ($Value -is [string] -and $Value.TrimStart().StartsWith('[') -and
        (Test-Json -Json $Value -ErrorAction SilentlyContinue)) { throw 'invalid_response' }
    $text = Select-BoundedText (,$Value)
    if ($Required -and $null -eq $text) { throw 'invalid_response' }
    return $text
}

function ConvertTo-BarrierAnalyticsSummary {
    param($Record)

    $rows = Get-OverviewCollection $Record.RawResponse 'ResultData'
    if ($rows.Length -gt 1) { throw 'invalid_response' }
    $enabled = $null
    if ($rows.Length) {
        # ConvertFrom-PurviewJsonValue enumerates arrays, including JSON-encoded singleton arrays.
        $source = $rows[0].TenantSettings
        if ($source -is [string]) {
            if (-not $source.TrimStart().StartsWith('{')) { throw 'invalid_response' }
        } else {
            Assert-ResponseObject $source
        }
        Assert-ResponseObject $Record.RawTenantSettings
        if (Test-ResponseField $Record.RawTenantSettings 'IsRiskSpotlightingAnalyticsEnabled') {
            $flag = $Record.RawTenantSettings.IsRiskSpotlightingAnalyticsEnabled
            # TryParse alone also accepts surrounding whitespace.
            if ($flag -is [string] -and $flag -notmatch '\A(true|false)\z') { throw 'invalid_response' }
            $enabled = Limit-Flag $flag
            if ($null -eq $enabled) { throw 'invalid_response' }
        }
    }
    if (-not [object]::Equals($Record.RiskSpotlightingAnalyticsEnabled, $enabled)) { throw 'invalid_response' }
    return @{
        riskSpotlightingAnalyticsEnabled = $enabled
        description = Get-SummaryText $Record.Description -Required
    }
}

function ConvertTo-TenantFilterSummary {
    param($Filters)

    # Object keys and group names can be tenant-defined. Only disclose known category labels.
    $known = @('regulation', 'service', 'group', 'status', 'assessment', 'actionStatus', 'category')
    $categories = [Collections.Generic.List[object]]::new()
    $isList = $Filters -is [array]
    if ($isList) {
        $groups = $Filters
    } else {
        Assert-ResponseObject $Filters
        $groups = if ($Filters -is [Collections.IDictionary]) { $Filters.psbase.Keys } else { $Filters.PSObject.Properties.Name }
    }
    $total = 0
    foreach ($group in $groups) {
        if ($isList) {
            Assert-ResponseObject $group
            if (-not $group.PSObject.Properties.Name) { throw 'invalid_response' }
            $name = $group.name
            $values = $group.values
            if ((Test-ResponseField $group 'values') -and $values -isnot [array]) { throw 'invalid_response' }
        } else {
            $name = $group
            $values = $Filters.$name
            if ($values -isnot [array]) {
                Assert-ResponseObject $values
                if ((Test-ResponseField $values 'values') -and $values.values -isnot [array]) { throw 'invalid_response' }
                $values = $values.values
            }
        }
        if ($null -ne $name -and ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name))) { throw 'invalid_response' }
        $count = $null
        if ($null -ne $values) {
            if ($values -isnot [array]) { throw 'invalid_response' }
            foreach ($entry in $values) {
                if ($entry -is [string]) {
                    $null = Get-SummaryText $entry -Required
                } else {
                    Assert-ResponseObject $entry
                }
            }
            $count = $values.Length
        }
        $total++
        if ($total -le 50) {
            $categories.Add(@{ name = if ($name -cin $known) { $name }; valueCount = $count })
        }
    }
    return @{ filterCategoryCount = $total; categories = $categories.ToArray() }
}

function Get-InsiderRiskPolicyCount {
    param($Response)

    $rows = $Response
    $lastPage = $null
    $total = $null
    if ($Response -isnot [array]) {
        Assert-ResponseObject $Response
        # Raw bypasses the DataInsights getter's service error check.
        if (-not [string]::IsNullOrWhiteSpace([string]$Response.ErrorData.ErrorMessage)) { throw 'upstream_failed' }
        $hasResults = Test-ResponseField $Response 'ResultData'
        if ($hasResults -eq (Test-ResponseField $Response 'value')) { throw 'invalid_response' }
        if ($hasResults) {
            $rows = $Response.ResultData
        } else {
            $rows = $Response.value
            # The proxy also supports a single policy object under value.
            if ($rows -isnot [array]) { $rows = ,$rows }
        }
        if (Test-ResponseField $Response 'LastPage') {
            $lastPage = $Response.LastPage
            if ($lastPage -isnot [bool]) { throw 'invalid_response' }
        }
        if (Test-ResponseField $Response 'TotalResultCount') {
            # DataInsights uses integer -1 for an unset total on the final page only.
            $reported = $Response.TotalResultCount
            $unset = $lastPage -eq $true -and ($reported -is [int] -or $reported -is [long]) -and $reported -eq -1
            if (-not $unset) { $total = Get-RequiredCount $reported }
        }
    }
    if ($rows -isnot [array]) { throw 'invalid_response' }
    foreach ($row in $rows) { Assert-ResponseObject $row }

    # GetInsiderRiskPolicy requests the first 200 records. A full page alone cannot establish the total.
    if ($lastPage -eq $false) {
        if ($rows.Length -eq 0 -or $null -eq $total -or $total -le $rows.Length) { throw 'invalid_response' }
        return $total
    }
    if (($null -ne $total -and $total -ne $rows.Length) -or
        ($null -eq $lastPage -and $null -eq $total -and $rows.Length -ge 200)) { throw 'invalid_response' }
    return $rows.Length
}

function ConvertTo-InsiderRiskSummary {
    param($Record)

    $raw = $Record.Raw
    Assert-ResponseObject $raw
    $status = $raw.TenantStatus
    Assert-ResponseObject $status
    Assert-ResponseObject $raw.McasEnabled
    Assert-ResponseObject $raw.IndicatorLimits
    # The settings getter wraps the nested -Raw result in @(). PolicyCount now counts envelopes.
    if ($raw.Policies -isnot [array] -or $raw.Policies.Length -ne 1 -or
        (Get-RequiredCount $Record.PolicyCount) -ne 1) { throw 'invalid_response' }
    $policyCount = Get-InsiderRiskPolicyCount $raw.Policies[0]
    $indicators = Get-OverviewCollection $raw 'CustomIndicators'
    if ((Get-RequiredCount $Record.CustomIndicatorCount) -ne $indicators.Length) { throw 'invalid_response' }

    # The status getters cast arbitrary values to bool and silently drop invalid machine counts.
    $flags = @{
        isComplianceOnboarded = $status.isComplianceOnboarded
        isMdatpOnboarded = $status.isMdatpOnboarded
        isMcasEnabled = $raw.McasEnabled.value
        isComplianceAlertsSharing = $status.complianceAlertsSharing
    }
    foreach ($key in $flags.Keys) {
        if ($flags[$key] -isnot [bool] -or $Record.$key -isnot [bool] -or $Record.$key -ne $flags[$key]) {
            throw 'invalid_response'
        }
    }
    $machines = Get-RequiredCount $status.supportedMachinesCount
    if ((Get-RequiredCount $Record.SupportedMachineCount) -ne $machines) { throw 'invalid_response' }
    return $flags + @{
        policyCount = $policyCount
        customIndicatorCount = $indicators.Length
        supportedMachineCount = $machines
    }
}

function Get-RequiredFlag {
    param($Value)
    if ($Value -isnot [bool]) { throw 'invalid_response' }
    return $Value
}

function ConvertTo-AuditOverview {
    param($Record)

    $config = $Record.Config
    $search = $Record.SearchResult.Raw
    Assert-ResponseObject $config
    Assert-ResponseObject $search
    $null = Get-ReportTime $config.UnifiedAuditLogFirstOptInDate
    # The audit getter explicitly supports a null pageResult for an empty history.
    if ($null -ne $search.pageResult) { $null = Get-OverviewCollection $search 'pageResult' }
    if (Test-ResponseField $search 'hasMorePages') { $null = Get-RequiredFlag $search.hasMorePages }
    $total = Get-RequiredCount $search.totalCount
    foreach ($field in 'pageNumber', 'totalPages', 'pageSize', 'currentPageResultCount', 'resultIndexOffset') {
        if (Test-ResponseField $search $field) { $null = Get-RequiredCount $search.$field }
    }
    $enabled = Get-RequiredFlag $config.UnifiedAuditLogIngestionEnabled
    if ($total -ne (Get-RequiredCount $Record.SearchTotalCount) -or
        $enabled -ne (Get-RequiredFlag $Record.UnifiedAuditLogEnabled)) { throw 'invalid_response' }
    return @{
        auditEnabled = Get-RequiredFlag $Record.AuditEnabled
        unifiedAuditLogEnabled = $enabled
        searchTotalCount = $total
        searchHasMorePages = Get-RequiredFlag $Record.SearchHasMorePages
    }
}

function ConvertTo-CommunicationOverview {
    param($Record)

    $service = $Record.ServiceSetting.Raw
    Assert-ResponseObject $service
    $maintenance = Get-RequiredFlag $service.IsMaintenanceMode
    $redirect = Get-RequiredFlag $service.ShouldRedirectToCcs
    $capability = $Record.Capability.Raw
    Assert-ResponseObject $capability
    $null = Get-RequiredFlag $capability.CBACCheckResult
    if (Test-ResponseField $capability 'CheckAll') { $null = Get-RequiredFlag $capability.CheckAll }

    $policies = Get-OverviewCollection $Record 'Policies'
    $templates = Get-OverviewCollection $Record 'NoticeTemplates'
    $settings = Get-OverviewCollection $Record 'Settings'
    $system = 0
    foreach ($policy in $policies) {
        Assert-ResponseObject $policy.Raw
        if (Get-RequiredFlag $policy.Raw.IsSystemPolicy) { $system++ }
    }
    foreach ($template in $templates) {
        Assert-ResponseObject $template.Raw
        if (-not (Get-SummaryText $template.Raw.Id) -and -not (Get-SummaryText $template.Raw.Name)) { throw 'invalid_response' }
    }
    foreach ($setting in $settings) {
        Assert-ResponseObject $setting.Raw
        $null = Get-SummaryText $setting.Raw.SettingType -Required
        $null = Get-ReportTime $setting.Raw.CreatedDateTime
        $null = Get-ReportTime $setting.Raw.LastModifiedDateTime
    }
    $summary = @{
        isMaintenanceMode = $maintenance
        shouldRedirectToCcs = $redirect
        policyCount = $policies.Length
        systemPolicyCount = $system
        customPolicyCount = $policies.Length - $system
        noticeTemplateCount = $templates.Length
        settingCount = $settings.Length
    }
    foreach ($field in $summary.Keys) {
        $value = if ($summary[$field] -is [bool]) { Get-RequiredFlag $Record.$field } else { Get-RequiredCount $Record.$field }
        if ($summary[$field] -ne $value) { throw 'invalid_response' }
    }
    return $summary
}

function ConvertTo-SettingsSummary {
    param([string]$Operation, $Record)

    Assert-ResponseObject $Record
    switch -CaseSensitive ($Operation) {
        'get_transport_journaling_config' {
            $voicemail = $Record.VoicemailJournalingEnabled
            $ndr = $Record.JournalingReportNdrTo
            if (($null -eq $voicemail -and $null -eq $ndr) -or
                ($null -ne $voicemail -and $voicemail -isnot [bool]) -or
                ($null -ne $ndr -and $ndr -isnot [string])) { throw 'invalid_response' }
            $destination = $ndr -replace '^[\s\uFEFF]+|[\s\uFEFF]+$', ''
            return @{
                voicemailJournalingEnabled = $voicemail
                journalingReportNdrToConfigured = $destination -notin @('', '<>')
            }
        }
        { $_ -cin @('get_insider_risk_activity_aggregates', 'get_insider_risk_agent_risk_aggregates') } {
            Assert-StrictResponse $Record.Raw
            $field = if ($Operation -ceq 'get_insider_risk_activity_aggregates') {
                'sensitiveLabeledAggregates'
            } else { 'agentRiskLevelAggregates' }
            $entries = $Record.Raw.$field
            if (-not (Test-ResponseField $Record 'Count')) { throw 'invalid_response' }
            $count = Get-JsonCount $Record.Count -Required
            if ($entries -isnot [array] -or $entries.Length -ne $count) { throw 'invalid_response' }
            foreach ($entry in $entries) { Assert-StrictResponse $entry }
            return @{ aggregateCount = $count }
        }
        'get_insider_risk_indicator_limits' {
            Assert-StrictResponse $Record.Raw
            $limits = $Record.Raw.variantLimits
            if ($null -ne $limits) { Assert-StrictResponse $limits }
            # The getter accepts numeric strings. Require integer tokens on the wire.
            return @{
                variantOverallLimit = Get-JsonCount $limits.overallDefLimit
                variantPerIndicatorLimit = Get-JsonCount $limits.maxDefLimitPerIndicator
            }
        }
        'get_device_health' {
            Assert-ResponseObject $Record.Raw
            $summary = @{}
            foreach ($window in 'updatedLast1Day', 'last1Day', 'last3Day', 'last7Day', 'last30Day') {
                $raw = $Record.Raw.$window
                Assert-SuccessfulResponse $raw
                # A floating-point token may already have rounded to an integer or underflowed to zero.
                if (-not (Test-ResponseField $raw 'Count') -or
                    ($raw.Count -isnot [int] -and $raw.Count -isnot [long])) { throw 'invalid_response' }
                $field = "${window}Count"
                $count = Get-RequiredCount $raw.Count
                if ($count -ne (Get-RequiredCount $Record.$field)) { throw 'invalid_response' }
                $summary[$field] = $count
            }
            return $summary
        }
        'get_audit_overview' { return ConvertTo-AuditOverview $Record }
        'get_communication_compliance_overview' { return ConvertTo-CommunicationOverview $Record }
        'get_ocr_settings' {
            $raw = $Record.Raw
            Assert-ResponseObject $raw
            return @{
                mode = Get-SummaryText $raw.Mode -Required
                isEnabled = Get-RequiredFlag $raw.Enabled
                isUsageBlocked = Get-RequiredFlag $raw.IsOcrUsageBlocked
                estimationState = Get-SummaryText $raw.OcrEstimationState
                distributionStatus = Get-SummaryText $raw.DistributionStatus
                distributionSyncStatus = Get-SummaryText $raw.DistributionSyncStatus
            }
        }
        'get_information_barrier_analytics_settings' { return ConvertTo-BarrierAnalyticsSummary $Record }
        'get_compliance_manager_tenant_filters' { return ConvertTo-TenantFilterSummary $Record.allEligibleFilters }
        'get_insider_risk_settings' { return ConvertTo-InsiderRiskSummary $Record }
    }
    if ($Operation -ceq 'get_dlp_settings') {
        $config = $Record.RawPolicyConfig
        Assert-ResponseObject $config
        $endpoint = $Record.EndpointDlpSetting
        Assert-ResponseObject $endpoint
        # The getter decodes JSON and enumerates values. Validate every projected
        # setting at its source, including duplicate rows, before using its summary.
        foreach ($row in $endpoint.Settings) {
            $value = $row.Raw.Value
            if ($row.Setting -in 'AdvancedClassificationEnabled', 'AuditFileActivity', 'BandwidthLimitEnabled') {
                if ($null -eq (Limit-Flag $value)) { throw 'invalid_response' }
            } elseif ($row.Setting -eq 'DailyBandwidthLimitInMB') {
                # The module normalizes this field to Int32 before projecting the first row.
                if ($null -eq (Limit-Count $value) -or $row.Value -isnot [int]) { throw 'invalid_response' }
            }
        }
        return @{
            applicationGroupCount = Get-DlpGroupCount $config 'DlpAppGroups' $Record.ApplicationGroupCount
            printerGroupCount = Get-DlpGroupCount $config 'DlpPrinterGroups' $Record.PrinterGroupCount
            fileExtensionGroupCount = Get-DlpGroupCount $config 'DlpExtensionGroups' $Record.FileExtensionGroupCount
            removableMediaGroupCount = Get-DlpGroupCount $config 'DlpRemovableMediaGroups' $Record.RemovableMediaGroupCount
            advancedClassificationEnabled = Limit-Flag $endpoint.AdvancedClassificationEnabled
            auditFileActivityEnabled = Limit-Flag $endpoint.AuditFileActivityEnabled
            bandwidthLimitEnabled = Limit-Flag $endpoint.BandwidthLimitEnabled
            dailyBandwidthLimitInMb = Limit-Count $endpoint.DailyBandwidthLimitInMb
        }
    }
    $raw = $Record.Raw
    Assert-ResponseObject $raw
    switch -CaseSensitive ($Operation) {
        'get_records_management_settings' {
            return @{
                enableRecordVersioning = Get-RecordSetting $raw.AdvancedRecordVersioningDisabled -Inverted
                allowDeletionOnSharePoint = Get-RecordSetting $raw.AllowKeepLabelDeletionSharePoint
                allowDeletionOnOneDrive = Get-RecordSetting $raw.AllowKeepLabelDeletionOneDrive
                allowEditingRecordProperties = Get-RecordSetting $raw.MetadataEditBlockingEnabled -Inverted
            }
        }
        'get_dlp_alert_insights' { return ConvertTo-AlertInsightSummary $Record }
        'get_data_connector_status' { return ConvertTo-ConnectorSummary $Record }
    }
}

function Get-OverviewCollection {
    param($Response, [string]$Field)

    Assert-ResponseObject $Response
    $rows = $Response.$Field
    if ($rows -isnot [array]) { throw 'invalid_response' }
    foreach ($row in $rows) {
        Assert-ResponseObject $row
    }
    return ,$rows
}

function Get-FullyScannedWorkloadCount {
    param($Rows)

    $total = 0L
    foreach ($row in $Rows) {
        if ($row.Name -isnot [string] -or $row.Name -ne 'Fully') { continue }
        # A missing Count can otherwise resolve to PowerShell's intrinsic object count.
        if ($row -is [Collections.IDictionary]) {
            $value = $row['Count']
        } else {
            $value = $row.PSObject.Properties['Count'].Value
        }
        $count = Limit-Count $value
        if ($null -eq $count -or $count -gt 9007199254740991L - $total) { return $null }
        $total += $count
    }
    return $total
}

function Get-SummaryIdentity {
    param($Record, [string[]]$IdFields, [string[]]$NameFields)

    # Validate every candidate, even if an earlier field supplied the identity.
    $id = $name = $null
    foreach ($field in $IdFields) {
        $candidate = Get-SummaryText $Record.$field
        $id ??= $candidate
    }
    foreach ($field in $NameFields) {
        $candidate = Get-SummaryText $Record.$field
        $name ??= $candidate
    }
    if (-not $id -and -not $name) { throw 'invalid_response' }
    return @{ id = $id; name = $name }
}

function Test-AdminAddress {
    param([string]$Value)

    # Inspect nested URL escapes without changing the returned metadata. Suppress
    # values still encoded after four passes to bound work on untrusted input.
    for ($depth = 0; $Value -match '%[0-9a-f]{2}'; $depth++) {
        if ($depth -ge 4) { return $true }
        $Value = [uri]::UnescapeDataString($Value)
    }
    return $Value -match '[@\uFF20\uFE6B]'
}

function ConvertTo-PortalSummary {
    param([string]$Operation, $Record)

    if ($Record -isnot [Collections.IDictionary] -and
        $Record.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
    if ($Operation -ceq 'search_activity_explorer') {
        return @{
            activity = Limit-Text $Record.Activity
            happened = Limit-Date $Record.Happened
            workload = Limit-Text $Record.Workload
            platform = Limit-Text $Record.Platform
        }
    }

    if ($Operation -ceq 'list_entra_roles') {
        return (ConvertTo-EntraRoleSummary $Record)
    }

    switch -CaseSensitive ($Operation) {
        'list_subscribed_skus' {
            $identity = Get-SummaryIdentity $Record 'id' 'skuPartNumber'
            if ($null -ne $Record.prepaidUnits) { Assert-ResponseObject $Record.prepaidUnits }
            return @{
                id = $identity.id
                skuId = Get-SummaryText $Record.skuId
                skuPartNumber = $identity.name
                capabilityStatus = Get-SummaryText $Record.capabilityStatus
                consumedUnits = Get-JsonCount $Record.consumedUnits
                prepaidEnabledUnits = Get-JsonCount $Record.prepaidUnits.enabled
                appliesTo = Get-SummaryText $Record.appliesTo
            }
        }
        'list_directory_roles' {
            $summary = Get-SummaryIdentity $Record 'id' 'displayName'
            $summary.roleTemplateId = Get-SummaryText $Record.roleTemplateId
            return $summary
        }
        'list_service_announcement_messages' {
            $identity = Get-SummaryIdentity $Record 'id' 'title'
            if ($null -ne $Record.isMajorChange -and $Record.isMajorChange -isnot [bool]) { throw 'invalid_response' }
            return @{
                id = $identity.id
                title = $identity.name
                category = Get-SummaryText $Record.category
                severity = Get-SummaryText $Record.severity
                isMajorChange = $Record.isMajorChange
                startDateTime = Get-ReportTime $Record.startDateTime
                lastModifiedDateTime = Get-ReportTime $Record.lastModifiedDateTime
            }
        }
        'list_conditional_access_policies' {
            $summary = Get-SummaryIdentity $Record 'id' 'displayName'
            $summary.state = Get-SummaryText $Record.state
            $summary.createdDateTime = Get-ReportTime $Record.createdDateTime
            $summary.modifiedDateTime = Get-ReportTime $Record.modifiedDateTime
            return $summary
        }
        'list_mcas_app_connectors' {
            $summary = Get-SummaryIdentity $Record 'id' 'name'
            $summary.status = Get-ConnectorScalar $Record.status
            $summary.appId = Get-ConnectorScalar $Record.appId
            return $summary
        }
        'list_role_definitions' {
            # The getter casts identity fields to strings and derives IsCustom from IsBuiltIn.
            $raw = $Record.Raw
            Assert-SuccessfulResponse $raw
            if ($null -ne $raw.RoleIdentifier) { Assert-ResponseObject $raw.RoleIdentifier }
            $id = Get-SummaryText $raw.RoleIdentifier.RoleId
            $name = Get-SummaryText $raw.DisplayName
            $roleName = Get-SummaryText $raw.RoleIdentifier.Name
            $name ??= $roleName
            if (-not $id -and -not $name) { throw 'invalid_response' }
            $builtIn = Get-RequiredFlag $raw.IsBuiltIn
            if ((Test-ResponseField $raw 'IsCustom') -and (Get-RequiredFlag $raw.IsCustom) -eq $builtIn) {
                throw 'invalid_response'
            }
            return @{
                id = $id
                name = $name
                roleType = Get-SummaryText $raw.RoleIdentifier.RoleType
                isEnabled = Get-RequiredFlag $raw.IsEnabled
                isBuiltIn = $builtIn
                isCustom = -not $builtIn
            }
        }
        'list_communication_compliance_notice_templates' {
            # Use the original text before the getter's string casts and date conversion.
            $raw = $Record.Raw
            Assert-SuccessfulResponse $raw
            $summary = Get-SummaryIdentity $raw 'Id' 'Name'
            $summary.createdDateTime = Get-ReportTime $raw.CreatedDateTime
            $summary.lastModifiedDateTime = Get-ReportTime $raw.LastModifiedDateTime
            return $summary
        }
        'list_insider_risk_tags' {
            $summary = Get-SummaryIdentity $Record @('Id', 'TagId') @('Name', 'DisplayName', 'TagName')
            $summary.tagType = Get-SummaryText $Record.TagType
            $summary.category = Get-SummaryText $Record.Category
            return $summary
        }
        'list_protection_compliance_policies' {
            $summary = Get-SummaryIdentity $Record @('PolicyId', 'PolicyGuid', 'Id', 'Identity',
                'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId') @('Name', 'DisplayName')
            $summary.mode = Get-SummaryText $Record.Mode
            $summary.enabled = $null
            foreach ($field in 'Enabled', 'IsEnabled', 'Disabled') {
                if (Test-ResponseField $Record $field) {
                    $flag = Get-RequiredFlag $Record.$field
                    if ($field -eq 'Disabled') { $flag = -not $flag }
                    if ($null -ne $summary.enabled -and $summary.enabled -ne $flag) { throw 'invalid_response' }
                    $summary.enabled = $flag
                }
            }
            return $summary
        }
        { $_ -cin $filePlanLists } {
            $summary = Get-SummaryIdentity $Record @('Id', 'Identity', 'Guid', 'ExchangeObjectId',
                'ImmutableIdentity', 'ImmutableId') @('Name', 'DisplayName', 'UnrestrictedName')
            $summary.readOnly = if (Test-ResponseField $Record 'ReadOnly') { Get-RequiredFlag $Record.ReadOnly }
            $summary.propertyType = Get-SummaryText $Record.PropertyType
            if ($Operation -ceq 'list_file_plan_citations') {
                $summary.jurisdiction = Get-SummaryText $Record.CitationJurisdiction
            }
            return $summary
        }
        { $_ -cin @('list_data_connectors', 'list_administrative_units') } {
            $raw = $Record.Raw
            Assert-ResponseObject $raw
            $name = Get-SummaryText $raw.DisplayName
            if ($Operation -ceq 'list_data_connectors') {
                $id = Get-SummaryText $raw.Name
                if (-not $id -and -not $name) { throw 'invalid_response' }
                return @{
                    id = $id
                    name = $name
                    category = Get-SummaryText $raw.Category
                    publisher = Get-SummaryText $raw.Publisher
                    isBuiltIn = Get-RequiredFlag $raw.IsBuiltIn
                    isInPreview = Get-RequiredFlag $raw.IsInPreview
                }
            }
            $id = Get-SummaryText $raw.Id
            if (-not $id -and -not $name) { throw 'invalid_response' }
            return @{
                id = $id
                name = $name
                membershipType = Get-SummaryText $raw.MembershipType
                visibility = Get-SummaryText $raw.Visibility
                isMemberManagementRestricted = Get-RequiredFlag $raw.IsMemberManagementRestricted
            }
        }
        'list_communication_compliance_settings' {
            # The getter supplies a default setting type and parses dates permissively.
            $raw = $Record.Raw
            Assert-ResponseObject $raw
            return @{
                settingType = Get-SummaryText $raw.SettingType -Required
                id = Get-SummaryText $raw.Id
                createdDateTime = Get-ReportTime $raw.CreatedDateTime
                lastModifiedDateTime = Get-ReportTime $raw.LastModifiedDateTime
            }
        }
        'list_dlp_sit_rule_packages' {
            $id = $null
            foreach ($field in 'RulePackageId', 'Id', 'Identity', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId') {
                $candidate = Get-SummaryText $Record.$field
                $id ??= $candidate
            }
            $name = Get-SummaryText $Record.Name
            $collectionName = Get-SummaryText $Record.RuleCollectionName
            $name ??= $collectionName
            if ($null -eq $id -and $null -eq $name) { throw 'invalid_response' }
            if ($null -ne $Record.IsDefault -and $Record.IsDefault -isnot [bool]) { throw 'invalid_response' }
            return @{
                id = $id
                name = $name
                isDefault = $Record.IsDefault
                version = Get-SummaryText $Record.Version
                publisher = Get-SummaryText $Record.Publisher
                rulePackId = Get-SummaryText $Record.RulePackId
            }
        }
        'list_insider_risk_policy_scoring_defaults' {
            # The getter casts Scenario to string. Validate its original type when available.
            $scenario = $Record.Scenario
            if ($null -ne $Record.Raw) { $scenario = $Record.Raw.Scenario }
            return @{
                scenario = Select-BoundedText (,$scenario)
                triggerGroupingCategoryCount = Get-CollectionFieldCount $Record.Raw 'TriggerGroupingCategories' -RequireArray
                indicatorGroupingCategoryCount = Get-CollectionFieldCount $Record.Raw 'IndicatorGroupingCategories' -RequireArray
                extensibleIndicatorGroupingCategoryCount = Get-CollectionFieldCount $Record.Raw 'ExtensibleIndicatorGroupingCategories' -RequireArray
                extensibleTriggerGroupingCategoryCount = Get-CollectionFieldCount $Record.Raw 'ExtensibleTriggerGroupingCategories' -RequireArray
            }
        }
        'list_compliance_manager_regulation_templates' {
            $id = Select-BoundedText @($Record.Id, $Record.TemplateId, $Record.RegulationTemplateId, $Record.ImmutableId)
            $name = Select-BoundedText @($Record.Name, $Record.Title)
            if ($null -eq $id -and $null -eq $name) { throw 'invalid_response' }
            return @{
                id = $id
                name = $name
                category = Select-BoundedText (,$Record.Category)
                certification = Select-BoundedText (,$Record.Certification)
                isPremium = Limit-Flag $Record.IsPremium
            }
        }
        'list_dlp_edm_schemas' {
            $id = Select-BoundedText @($Record.Id, $Record.SchemaId, $Record.ImmutableId)
            $name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.DataStoreName)
            if ($null -eq $id -and $null -eq $name) { throw 'invalid_response' }
            return @{
                id = $id
                name = $name
                description = Select-BoundedText (,$Record.Description)
                dataStoreName = Select-BoundedText (,$Record.DataStoreName)
                created = (Limit-Date $Record.Created) ?? (Limit-Date $Record.CreatedDateTime)
                modified = (Limit-Date $Record.Modified) ?? (Limit-Date $Record.LastModifiedDateTime)
            }
        }
        'list_ediscovery_case_admins' {
            # Principal-only records are valid. Never fall back to member names or addresses.
            $summary = @{ id = $null; roleName = $null; type = $null }
            $hasIdentity = $false
            foreach ($field in 'Id', 'Guid', 'ExchangeObjectId', 'ImmutableId', 'ImmutableIdentity', 'AdminId',
                'UserId', 'Identity', 'User', 'UserPrincipalName', 'PrimarySmtpAddress', 'Name', 'DisplayName', 'UnrestrictedName',
                'RoleName', 'Type', 'RoleType') {
                $value = $Record.$field
                if ($null -eq $value) { continue }
                if ($value -isnot [string] -and $value -isnot [guid]) { throw 'invalid_response' }
                # Encoded arrays and objects can hide member data inside a string.
                if ($value -match '\A[\s\uFEFF]*[\[{]' -and
                    (Test-Json -Json $value.Replace([char]0xFEFF, [char]' ') -ErrorAction SilentlyContinue)) {
                    throw 'invalid_response'
                }
                $text = Select-BoundedText (,$value)
                if ($null -eq $text) { continue }
                if ($field -notin 'RoleName', 'Type', 'RoleType') { $hasIdentity = $true }
                # Check the full field before truncation can hide an address separator.
                if (Test-AdminAddress $value) { continue }
                if ($field -eq 'RoleName') { $summary.roleName = $text }
                elseif ($field -in 'Type', 'RoleType') { $summary.type ??= $text }
                elseif ($field -in 'Id', 'Guid', 'ExchangeObjectId', 'ImmutableId', 'ImmutableIdentity', 'AdminId') {
                    $summary.id ??= $text
                }
            }
            if (-not $hasIdentity) { throw 'invalid_response' }
            return $summary
        }
        'list_ediscovery_role_mappings' {
            $id = Select-BoundedText @($Record.RoleId, $Record.Id, $Record.ImmutableId)
            $displayName = Select-BoundedText (,$Record.DisplayName)
            $roleName = Select-BoundedText (,$Record.RoleName)
            if ($null -eq $id -and $null -eq $displayName -and $null -eq $roleName) { throw 'invalid_response' }
            $groups = $Record.RoleGroups
            if (Test-ResponseField $Record 'Raw') { $groups = $Record.Raw.roleGroups }
            $groupCount = if ($null -eq $groups) {
                0
            } elseif ($groups -is [Collections.IList]) {
                @($groups | Where-Object {
                    $_ -is [Collections.IDictionary] -or
                    ($null -ne $_ -and $_.PSObject.BaseObject -is [Management.Automation.PSCustomObject])
                }).Count
            }
            return @{
                id = $id
                displayName = $displayName
                roleName = $roleName
                roleType = Select-BoundedText (,$Record.RoleType)
                roleGroupCount = $groupCount
            }
        }
        { $_ -cin @('get_insider_risk_tenant_status', 'get_communication_compliance_service_settings') } {
            # The module casts wire values. Validate and project Raw when the getter retains it.
            $wire = $Record
            if (Test-ResponseField $Record 'Raw') { $wire = $Record.Raw }
            if ($null -eq $wire -or $wire -is [Collections.IList] -or
                ($wire -isnot [Collections.IDictionary] -and
                    $wire.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject])) { throw 'invalid_response' }
            if ($Operation -ceq 'get_insider_risk_tenant_status') {
                return @{
                    isComplianceOnboarded = Limit-Flag $wire.IsComplianceOnboarded
                    isMdatpOnboarded = Limit-Flag $wire.IsMdatpOnboarded
                    complianceAlertsSharing = (Limit-Flag $wire.ComplianceAlertsSharing) ?? (Limit-Flag $wire.IsComplianceAlertsSharing)
                    supportedMachinesCount = (Limit-Count $wire.SupportedMachinesCount) ?? (Limit-Count $wire.SupportedMachineCount)
                    totalMachinesCount = (Limit-Count $wire.TotalMachinesCount) ?? (Limit-Count $wire.TotalMachineCount)
                }
            }
            return @{
                id = Select-BoundedText @($wire.Id, $wire.ImmutableId)
                isMaintenanceMode = Limit-Flag $wire.IsMaintenanceMode
                shouldRedirectToCcs = Limit-Flag $wire.ShouldRedirectToCcs
            }
        }
        'list_compliance_manager_assessments' {
            # Keep a single field as one candidate even when its value is an array.
            $name = Select-BoundedText (,$Record.Name)
            $templateId = Select-BoundedText (,$Record.TemplateId)
            if ($null -eq $name -and $null -eq $templateId) { throw 'invalid_response' }
            return @{
                name = $name
                groupName = Limit-Text $Record.GroupName
                groupId = Limit-Text $Record.GroupId
                productName = Limit-Text $Record.ProductName
                regulationName = Limit-Text $Record.RegulationName
                regulationId = Limit-Text $Record.RegulationId
                templateId = $templateId
            }
        }
        'list_compliance_manager_improvement_actions' {
            $id = Select-BoundedText (,$Record.Id)
            $title = Select-BoundedText (,$Record.Title)
            if ($null -eq $id -and $null -eq $title) { throw 'invalid_response' }
            return @{
                id = $id
                title = $title
                serviceName = Limit-Text $Record.ServiceName
                actionStatus = Limit-Text $Record.ActionStatus
                score = Limit-Number $Record.Score
                maxScore = Limit-Number $Record.MaxScore
            }
        }
        'list_management_role_assignments' {
            $role = Select-BoundedText (,$Record.Role)
            if ($null -eq $role) { throw 'invalid_response' }
            return @{
                role = $role
                roleAssigneeType = Limit-Text $Record.RoleAssigneeType
                assignmentMethod = Limit-Text $Record.AssignmentMethod
                enabled = (Limit-Flag $Record.Enabled) ?? (Limit-Flag $Record.IsEnabled)
            }
        }
        'list_role_assignment_policies' {
            $id = Select-BoundedText @($Record.Guid, $Record.ExchangeObjectId, $Record.ImmutableIdentity,
                $Record.Identity, $Record.Id, $Record.ImmutableId)
            $name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.UnrestrictedName)
            if ($null -eq $id -and $null -eq $name) { throw 'invalid_response' }
            return @{
                id = $id
                name = $name
                isDefault = Limit-Flag $Record.IsDefault
                description = Limit-Text $Record.Description
                assignedRoleCount = Get-CollectionFieldCount $Record 'AssignedRoles'
            }
        }
        'list_case_hold_rules' {
            $id = Select-BoundedText @($Record.RuleId, $Record.Guid, $Record.ExchangeObjectId,
                $Record.ImmutableIdentity, $Record.Identity, $Record.Id, $Record.ImmutableId)
            $name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.UnrestrictedName)
            if ($null -eq $id -and $null -eq $name) { throw 'invalid_response' }
            $disabled = (Limit-Flag $Record.Disabled) ?? (Limit-Flag $Record.IsDisabled)
            $enabled = (Limit-Flag $Record.Enabled) ?? (Limit-Flag $Record.IsEnabled)
            if ($null -eq $enabled -and $null -ne $disabled) { $enabled = -not $disabled }
            if ($null -eq $disabled -and $null -ne $enabled) { $disabled = -not $enabled }
            return @{
                id = $id
                name = $name
                policy = Select-BoundedText @($Record.Policy, $Record.PolicyName, $Record.PolicyId, $Record.PolicyGuid)
                disabled = $disabled
                enabled = $enabled
            }
        }
    }

    $summary = switch -CaseSensitive ($Operation) {
        'list_transport_rules' {
            @{
                id = Select-BoundedText (,$Record.RuleId)
                state = Limit-Text $Record.State
                mode = Limit-Text $Record.Mode
                priority = Limit-Number $Record.Priority
                description = Select-BoundedText @($Record.Description, $Record.Comments)
            }
        }
        'list_accepted_domains' {
            @{
                domainName = Limit-Text $Record.DomainName
                domainType = Limit-Text $Record.DomainType
                default = Limit-Flag $Record.Default
            }
        }
        'list_inbound_connectors' {
            @{
                connectorType = Select-BoundedText (,$Record.ConnectorType)
                enabled = Limit-Flag $Record.Enabled
                requireTls = Limit-Flag $Record.RequireTls
                comment = Select-BoundedText (,$Record.Comment)
            }
        }
        'list_outbound_connectors' {
            @{
                connectorType = Select-BoundedText (,$Record.ConnectorType)
                enabled = Limit-Flag $Record.Enabled
                tlsSettings = Select-BoundedText (,$Record.TlsSettings)
                useMxRecord = Limit-Flag $Record.UseMXRecord
                comment = Select-BoundedText (,$Record.Comment)
            }
        }
        'list_remote_domains' {
            @{
                domainName = Limit-Text $Record.DomainName
                autoForwardEnabled = Limit-Flag $Record.AutoForwardEnabled
                autoReplyEnabled = Limit-Flag $Record.AutoReplyEnabled
            }
        }
        'list_device_configuration_policies' {
            if ($Record.Enabled -is [array] -or $Record.IsEnabled -is [array]) { throw 'invalid_response' }
            foreach ($key in @('PolicyId', 'PolicyGuid', 'Guid', 'ExchangeObjectId', 'ImmutableIdentity', 'Identity',
                    'Id', 'ImmutableId', 'Name', 'DisplayName', 'UnrestrictedName', 'Mode')) {
                $value = $Record.$key
                if ($null -ne $value -and $value -isnot [string] -and $value -isnot [guid]) { throw 'invalid_response' }
            }
            @{
                id = Select-BoundedText @($Record.PolicyId, $Record.PolicyGuid)
                enabled = (Limit-Flag $Record.Enabled) ?? (Limit-Flag $Record.IsEnabled)
                mode = Limit-Text $Record.Mode
            }
        }
        'list_device_tenant_policies' {
            @{
                id = Select-BoundedText @($Record.PolicyId, $Record.PolicyGuid)
                enabled = (Limit-Flag $Record.Enabled) ?? (Limit-Flag $Record.IsEnabled)
                mode = Limit-Text $Record.Mode
                comment = Select-BoundedText @($Record.Comment, $Record.Description)
            }
        }
    }
    if ($null -ne $summary) {
        $summary.id ??= Select-BoundedText @($Record.Guid, $Record.ExchangeObjectId, $Record.ImmutableIdentity,
            $Record.Identity, $Record.Id, $Record.ImmutableId)
        $summary.name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.UnrestrictedName)
        if ([string]::IsNullOrWhiteSpace($summary.id) -and [string]::IsNullOrWhiteSpace($summary.name)) { throw 'invalid_response' }
        return $summary
    }

    $item = @{ name = Select-BoundedText @($Record.DisplayName, $Record.Name) }
    if ($Operation -ceq 'list_supervisory_review_rules') {
        $item.id = Select-BoundedText @($Record.RuleId, $Record.Guid, $Record.ExchangeObjectId,
            $Record.ImmutableIdentity, $Record.Identity, $Record.Id, $Record.ImmutableId)
        $item.name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.UnrestrictedName)
        $item.policy = Select-BoundedText @($Record.Policy, $Record.PolicyName, $Record.PolicyId, $Record.PolicyGuid)
        $item.state = Limit-Text $Record.State
    } elseif ($Operation -cin $ruleOperations) {
        $item.id = Select-BoundedText @($Record.RuleId, $Record.Id, $Record.ImmutableId,
            $Record.ImmutableIdentity, $Record.Guid, $Record.Identity, $Record.ExchangeObjectId)
        $item.name ??= Select-BoundedText @($Record.UnrestrictedName)
        $item.policy = Select-BoundedText @($Record.PolicyName, $Record.Policy, $Record.PolicyId, $Record.PolicyGuid)
    } elseif ($Operation -cin @('list_app_retention_policies', 'list_hold_compliance_policies',
            'list_supervisory_review_policies', 'list_exchange_retention_policies')) {
        $item.id = Select-BoundedText @($Record.PolicyId, $Record.PolicyGuid, $Record.Id, $Record.Identity,
            $Record.Guid, $Record.ImmutableId, $Record.ImmutableIdentity, $Record.ExchangeObjectId)
    } else {
        $item.id = Select-BoundedText @($Record.Id, $Record.Identity, $Record.Guid, $Record.ImmutableId,
            $Record.PolicyId, $Record.RuleId, $Record.ScopeId, $Record.SegmentId, $Record.SenseMachineId)
    }
    if ($Operation -cmatch '_policies$|_rules$' -and $Operation -cnotin @(
            'list_communication_compliance_policies', 'list_exchange_retention_policies', 'list_journal_rules')) {
        if ($Operation -cne 'list_audit_log_retention_policies') { $item.mode = Limit-Text $Record.Mode }
        $item.enabled = if ($Operation -ceq 'list_supervisory_review_rules') {
            (Limit-Flag $Record.Enabled) ?? (Limit-Flag $Record.IsEnabled)
        } else {
            Limit-Flag ($Record.Enabled ?? $Record.IsEnabled)
        }
        if ($null -eq $item.enabled -and $Record.Disabled -is [bool]) { $item.enabled = -not $Record.Disabled }
    }
    switch -CaseSensitive ($Operation) {
        'list_retention_events' {
            $item.id = Select-BoundedText @($Record.Id, $Record.EventId, $Record.Identity, $Record.Guid)
            $item.eventType = Select-BoundedText @($Record.EventType, $Record.EventTypeName)
            $item.eventStatus = Select-BoundedText @($Record.EventStatus, $Record.Status)
            $item.created = (Limit-Date $Record.Created) ?? (Limit-Date $Record.CreatedDateTime) ??
                (Limit-Date $Record.CreatedTime) ?? (Limit-Date $Record.WhenCreated)
        }
        'list_file_plan_departments' {
            $item.id = Select-BoundedText @($Record.Id, $Record.Identity, $Record.Guid, $Record.ExchangeObjectId,
                $Record.ImmutableIdentity, $Record.ImmutableId)
            $item.name = Select-BoundedText @($Record.Name, $Record.DisplayName, $Record.UnrestrictedName)
            $item.description = Limit-Text $Record.Description
        }
        'list_dlp_keyword_dictionaries' {
            $item.id = Select-BoundedText @($Record.DictionaryId, $Record.KeywordDictionaryId, $Record.Id,
                $Record.Identity, $Record.Guid, $Record.ImmutableId, $Record.ImmutableIdentity, $Record.ExchangeObjectId)
            $item.description = Limit-Text $Record.Description
        }
        'list_exchange_retention_policies' {
            $item.isDefault = Limit-Flag $Record.IsDefault
            $item.tagCount = Get-CollectionFieldCount $Record 'RetentionPolicyTagLinks'
        }
        'list_exchange_retention_tags' {
            $item.id = Select-BoundedText @($Record.Id, $Record.Identity, $Record.Guid, $Record.ImmutableId,
                $Record.ImmutableIdentity, $Record.ExchangeObjectId, $Record.RetentionId)
            $item.type = Limit-Text $Record.Type
            $item.retentionAction = Limit-Text $Record.RetentionAction
            $item.ageLimitForRetention = Limit-Text $Record.AgeLimitForRetention
            $item.retentionEnabled = Limit-Flag $Record.RetentionEnabled
        }
        'list_journal_rules' {
            $item.id = Select-BoundedText @($Record.RuleId, $Record.Id, $Record.ImmutableId,
                $Record.ImmutableIdentity, $Record.Guid, $Record.ExchangeObjectId, $Record.Identity)
            $item.journalEmailAddress = Limit-Text $Record.JournalEmailAddress
            $item.scope = Limit-Text $Record.Scope
            $item.enabled = Limit-Flag $Record.Enabled
        }
        'list_management_roles' {
            $item.id = Select-BoundedText @($Record.RoleId, $Record.Id, $Record.Identity, $Record.Guid,
                $Record.ImmutableId, $Record.ImmutableIdentity, $Record.ExchangeObjectId)
            $item.roleType = Limit-Text $Record.RoleType
            $item.description = Limit-Text $Record.Description
        }
        'list_role_groups' {
            $item.id = Select-BoundedText @($Record.RoleGroupId, $Record.RoleId, $Record.Id, $Record.Identity,
                $Record.Guid, $Record.ImmutableId, $Record.ExchangeObjectId)
            $item.isBuiltIn = Limit-Flag $Record.IsBuiltIn
            $item.isEnabled = Limit-Flag ($Record.IsEnabled ?? $Record.Enabled)
            $item.roleCount = Limit-Count ($Record.RoleCount ?? @($Record.RoleNames ?? @()).Count)
        }
        'list_sensitivity_labels' { $item.priority = Limit-Count $Record.Priority }
        'list_retention_labels' { $item.retentionDays = Limit-Count ($Record.RetentionDuration ?? $Record.RetentionDays) }
        'list_sensitive_information_types' { $item.publisher = Limit-Text $Record.Publisher }
        'list_alert_policies' {
            $item.severity = Limit-Text $Record.Severity
            $item.workload = Limit-Text $Record.Workload
        }
        'list_adaptive_scopes' { $item.locationType = Limit-Text $Record.LocationType }
        { $_ -cin @('list_information_barrier_policies', 'list_information_barrier_segments', 'list_communication_compliance_policies') } {
            $item.state = Limit-Text $Record.State
        }
        'list_trainable_classifiers' { $item.type = Limit-Text $Record.Type }
        'list_ediscovery_cases' { $item.status = Limit-Text $Record.Status }
        'list_audit_log_retention_policies' {
            $item.id ??= Select-BoundedText @($Record.ExchangeObjectId)
            $item.retentionDuration = Limit-Text $Record.RetentionDuration
            $item.priority = Limit-Count $Record.Priority
        }
        'list_compliance_searches' {
            $item.id ??= Select-BoundedText @($Record.SearchId, $Record.ExchangeObjectId)
            $item.status = Limit-Text $Record.Status
            $item.caseName = Limit-Text ($Record.CaseName ?? $Record.Case)
            $item.createdTime = Limit-Date ($Record.CreatedTime ?? $Record.CreatedDateTime)
        }
        'list_compliance_search_actions' {
            $item.id ??= Select-BoundedText @($Record.ActionId, $Record.ExchangeObjectId)
            $item.searchName = Limit-Text $Record.SearchName
            $item.action = Select-BoundedText @($Record.Action, $Record.ActionType)
            $item.status = Limit-Text $Record.Status
            $item.createdTime = Limit-Date ($Record.CreatedTime ?? $Record.CreatedDateTime)
        }
        'list_compliance_cases' {
            $item.id ??= Select-BoundedText @($Record.CaseId, $Record.ExchangeObjectId)
            $item.status = Limit-Text $Record.Status
            $item.caseType = Limit-Text $Record.CaseType
            $item.createdTime = Limit-Date ($Record.CreatedDateTime ?? $Record.CreatedTime)
        }
        'list_devices' {
            $item.osPlatform = Limit-Text $Record.OsPlatform
            $item.healthStatus = Limit-Text $Record.HealthStatus
            $item.lastSeen = Limit-Date $Record.LastSeen
        }
    }
    if ($Operation -cin @('list_audit_log_retention_policies', 'list_compliance_searches',
            'list_compliance_search_actions', 'list_compliance_cases', 'list_app_retention_policies',
            'list_hold_compliance_policies', 'list_supervisory_review_policies', 'list_role_groups',
            'list_dlp_keyword_dictionaries', 'list_management_roles')) {
        $item.name ??= Select-BoundedText @($Record.UnrestrictedName)
    }
    if ($null -eq $item.id -and $null -eq $item.name) { throw 'invalid_response' }
    return $item
}

function Invoke-ReadCommand {
    param([string]$Command, [hashtable]$Options = @{}, [ref]$PendingNotFound, [hashtable]$GraphWindow)

    # Capture nested transport failures even when a public getter wraps the error.
    $readErrors = [Collections.Generic.List[object]]::new()
    $failure = $null
    try {
        $result = @(& $module {
                param($Name, $ReadOptions, $Errors, $AssertSuccess, $Window)
                $noticeList = $Name -ceq 'Get-PurviewCommunicationComplianceNoticeTemplate'
                $dataInsightsList = $Name -cin @('Get-PurviewProtectionCompliancePolicy', 'Get-PurviewInsiderRiskTag')
                $strictCollection = $null -ne $Window -or $Name -ceq 'Get-PurviewMcasAppConnector'
                # Scope transport defaults to this getter so singleton arrays and invalid offsets survive validation.
                if ($Name -cin @('Get-PurviewInsiderRiskActivityAggregate', 'Get-PurviewInsiderRiskAgentRiskAggregate',
                        'Get-PurviewInsiderRiskIndicatorLimit')) {
                    $PSDefaultParameterValues = @{
                        'Invoke-PurviewRegisteredRoute:PreserveJsonArray' = $true
                        'Invoke-PurviewProxyRequest:PreserveJsonArray' = $true
                        'Invoke-PurviewProxyRequest:PreserveJsonDateStrings' = $true
                        'Invoke-PurviewProxyRequest:ValidateJsonMemberNames' = $true
                    }
                } elseif ($Name -cin @('Get-PurviewTransportJournalingConfig', 'Get-PurviewEDiscoveryCaseAdmin')) {
                    $PSDefaultParameterValues = @{ 'ConvertFrom-Json:DateKind' = 'String' }
                } elseif ($dataInsightsList) {
                    # Both DataInsights getters already request PreserveJsonArray.
                    $PSDefaultParameterValues = @{
                        'Invoke-PurviewProxyRequest:PreserveJsonDateStrings' = $true
                        'Invoke-PurviewProxyRequest:ValidateJsonMemberNames' = $true
                    }
                } elseif ($noticeList -or $Name -cin @('Get-PurviewAuditOverview', 'Get-PurviewCommunicationComplianceOverview', 'Get-PurviewOcrSetting',
                        'Get-PurviewRoleDefinition', 'Get-PurviewDeviceHealth')) {
                    $PSDefaultParameterValues = @{
                        'Invoke-PurviewRegisteredRoute:PreserveJsonArray' = $true
                        'Invoke-PurviewProxyRequest:PreserveJsonDateStrings' = $true
                        'Invoke-PurviewProxyRequest:ValidateJsonMemberNames' = $true
                    }
                    if ($Name -ceq 'Get-PurviewAuditOverview') {
                        # Config uses the portal transport, which otherwise enumerates singleton arrays.
                        $PSDefaultParameterValues['Invoke-PurviewPortalRequest:RequireJsonObject'] = $true
                        $PSDefaultParameterValues['ConvertFrom-Json:DateKind'] = 'String'
                    }
                    # These getters discard the outer envelope or coerce a primitive. Check it
                    # before forwarding the same result, without another request or module edits.
                    $registeredRoute = Get-Command Invoke-PurviewRegisteredRoute -CommandType Function
                    function Invoke-PurviewRegisteredRoute {
                        [CmdletBinding()]
                        param($Name, $Headers, $TenantId, $Body, $PlaceholderValues, [string]$ExpectedProxyGetUri, [switch]$PreserveJsonArray, [string]$OpaqueJsonProperty,
                            [switch]$RequireHttp200, [switch]$ValidateJsonMemberNames)
                        $wire = & $registeredRoute @PSBoundParameters
                        if ($Name -ceq 'GetPurviewRoleDefinition') {
                            # Only enumerate after validating the top-level array expected by the getter.
                            if ($wire -isnot [array]) { throw 'invalid_response' }
                            foreach ($row in $wire) {
                                if ($row.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
                            }
                            return $wire
                        }
                        if ($Name -ceq 'GetAuditEnabled') {
                            if ($wire -isnot [bool]) { throw 'invalid_response' }
                            return $wire
                        }
                        if ($wire.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
                        if ($Name -cin @('GetCommunicationCompliancePolicy', 'GetCommunicationComplianceNoticeTemplate')) {
                            if ($noticeList) {
                                & $AssertSuccess $wire
                                if ($null -ne $wire.PSObject.Properties['ResultData']) { throw 'invalid_response' }
                            } else {
                                # The overview reports service errors separately from malformed data.
                                if (-not [string]::IsNullOrWhiteSpace([string]$wire.ErrorData.ErrorMessage)) { throw 'upstream_failed' }
                                if ($null -ne $wire.PSObject.Properties['error']) { throw 'invalid_response' }
                            }
                            if ($wire.value -isnot [array]) { throw 'invalid_response' }
                            foreach ($row in $wire.value) {
                                if ($row.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
                            }
                        }
                        if ($Name -ceq 'GetPurviewOcrConfiguration' -and
                            ($wire.ResultData -isnot [array] -or $wire.ResultData.Length -ne 1 -or $wire.ErrorData.ErrorMessage)) {
                            throw 'invalid_response'
                        }
                        return $wire
                    }
                } elseif ($strictCollection -or $Name -cin @('Get-PurviewDataConnector', 'Get-PurviewAdministrativeUnit')) {
                    $PSDefaultParameterValues = @{
                        'Invoke-PurviewRegisteredRoute:PreserveJsonArray' = $true
                        'Invoke-PurviewProxyRequest:PreserveJsonArray' = $true
                        'Invoke-PurviewProxyRequest:PreserveJsonDateStrings' = $true
                        'Invoke-PurviewProxyRequest:ValidateJsonMemberNames' = $true
                    }
                    # The catalog and Graph continuation pages use the proxy directly.
                    # Missing collections must not turn into successful empty lists.
                    $collectionField = switch ($Name) {
                        'Get-PurviewDataConnector' { 'Results' }
                        'Get-PurviewMcasAppConnector' { 'data' }
                        default { 'value' }
                    }
                    function Assert-CollectionSuccess {
                        param($Record)
                        & $AssertSuccess $Record
                        foreach ($field in $Record.PSObject.Properties) {
                            if ($field.Name -match '^(?:Error|InnerError)' -and
                                (Test-PurviewComplianceAdminErrorData -Value $field.Value)) { throw 'invalid_response' }
                        }
                    }
                    $proxyRequest = Get-Command Invoke-PurviewProxyRequest -CommandType Function
                    function Invoke-PurviewProxyRequest {
                        [CmdletBinding()]
                        param($Path, $Uri, $Method, $Headers, $TenantId, [switch]$RawResponse, [switch]$GraphContinuation,
                            [switch]$PreserveJsonArray, [switch]$PreserveJsonDateStrings, [switch]$ValidateJsonMemberNames)
                        if ($GraphContinuation) {
                            # The getter has already validated the link. End its loop locally once
                            # enough actual messages have arrived, even across sparse Graph pages.
                            if ($Window.Operation -ceq 'list_service_announcement_messages' -and $Window.Seen -ge $Window.End) {
                                return [pscustomobject]@{ value = @() }
                            }
                            # The proxy replaces continuation errors with a generic message.
                            # Retain only the status for the existing error mapper.
                            $sessionRequest = Get-Command Invoke-PurviewSessionWebRequest -CommandType Function
                            function Invoke-PurviewSessionWebRequest {
                                param($Request, $ExcludeDefaultHeaders)
                                $response = & $sessionRequest @PSBoundParameters
                                if ($response.StatusCode -in 401, 403, 404) {
                                    $exception = [InvalidOperationException]::new()
                                    $exception.Data['StatusCode'] = [int]$response.StatusCode
                                    $Errors.Add([Management.Automation.ErrorRecord]::new(
                                        $exception, 'PurviewContinuationFailed', 'InvalidResult', $null))
                                }
                                return $response
                            }
                        }
                        $wire = & $proxyRequest @PSBoundParameters
                        if ($wire.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject] -or
                            $wire.$collectionField -isnot [array] -or $wire.ErrorMessage -or $null -ne $wire.error) {
                            throw 'invalid_response'
                        }
                        # Check every Graph page before the getter discards its envelope.
                        if ($strictCollection) { Assert-CollectionSuccess $wire }
                        foreach ($row in $wire.$collectionField) {
                            if ($row.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) { throw 'invalid_response' }
                            if ($strictCollection) { Assert-CollectionSuccess $row }
                            if ($null -ne $Window) {
                                # Validate the entire page before any later HTTP error can mask a bad row.
                                $summary = & $Window.Project $Window.Operation $row
                                if ($Window.Seen -ge $Window.Start -and $Window.Seen -lt $Window.End) {
                                    $Window.Items.Add($summary)
                                }
                                $Window.Seen++
                            }
                        }
                        return $wire
                    }
                } elseif ($Name -cin @('Get-PurviewCommunicationComplianceSetting', 'Get-PurviewInformationBarrierAnalyticsSetting',
                        'Get-PurviewComplianceManagerTenantFilter', 'Get-PurviewInsiderRiskSetting')) {
                    $PSDefaultParameterValues = @{ 'Invoke-PurviewRegisteredRoute:PreserveJsonArray' = $true }
                    if ($Name -cin @('Get-PurviewCommunicationComplianceSetting', 'Get-PurviewComplianceManagerTenantFilter')) {
                        $PSDefaultParameterValues['Invoke-PurviewProxyRequest:PreserveJsonDateStrings'] = $true
                    } elseif ($Name -ceq 'Get-PurviewInsiderRiskSetting') {
                        # Preserve paging metadata and null entries in the existing nested read.
                        $PSDefaultParameterValues['Get-PurviewInsiderRiskPolicy:Raw'] = $true
                    }
                } elseif ($Name -ceq 'Get-PurviewDlpAlertInsight') {
                    $PSDefaultParameterValues = @{ 'Invoke-PurviewProxyRequest:PreserveJsonDateStrings' = $true }
                }
                try {
                    if ($dataInsightsList -or $Name -cin @('Get-PurviewFilePlanPropertyAuthority', 'Get-PurviewFilePlanPropertyCategory',
                            'Get-PurviewFilePlanPropertyCitation', 'Get-PurviewFilePlanPropertyReferenceId', 'Get-PurviewFilePlanPropertySubCategory')) {
                        # Both transports preserve arrays. Admin always checks duplicate keys.
                        if (-not $dataInsightsList) { $PSDefaultParameterValues = @{ 'ConvertFrom-Json:DateKind' = 'String' } }
                        $wire = & $Name -Raw -ErrorAction Stop -ErrorVariable captured
                        $rows = $wire
                        if ($wire -isnot [array]) {
                            & $AssertSuccess $wire
                            $rows = $wire.value
                            if ($null -ne $wire.PSObject.Properties['ResultData']) {
                                if (-not $dataInsightsList -or $null -ne $wire.PSObject.Properties['value']) { throw 'invalid_response' }
                                $rows = $wire.ResultData
                                # DataInsights can signal an empty final page with null instead of an array.
                                if ($null -eq $rows -and $wire.LastPage -is [bool] -and $wire.LastPage) {
                                    $code = $wire.ResultCode
                                    if (($code -is [string] -and $code.Equals('NoContent', [StringComparison]::OrdinalIgnoreCase)) -or
                                        (($code -is [int] -or $code -is [long]) -and $code -eq 204)) {
                                        # Errors can lack a message. Ignore only empty error templates.
                                        foreach ($field in $wire.PSObject.Properties) {
                                            if ($field.Name -match '^(?:Error|InnerError)' -and
                                                (Test-PurviewComplianceAdminErrorData -Value $field.Value)) {
                                                throw 'invalid_response'
                                            }
                                        }
                                        $rows = @()
                                    }
                                }
                            }
                            if ($rows -isnot [array]) { throw 'invalid_response' }
                        }
                        foreach ($row in $rows) {
                            & $AssertSuccess $row
                            if ($null -ne $row.PSObject.Properties['ResultData'] -or $null -ne $row.PSObject.Properties['value']) {
                                throw 'invalid_response'
                            }
                        }
                        if ($dataInsightsList) { return $rows }
                        Resolve-PurviewRecordCollection -Response $wire -RecordProperties @(
                            'Id', 'Identity', 'Guid', 'ExchangeObjectId', 'ImmutableIdentity', 'ImmutableId',
                            'Name', 'DisplayName', 'UnrestrictedName')
                    } elseif ($Name -ceq 'Get-PurviewDlpSensitiveInformationTypeRulePackage') {
                        # The public getter skips null rows. Reuse its envelope parser without SkipNullRecord.
                        $packages = & $Name -Raw -ErrorAction Stop -ErrorVariable captured
                        if ($null -eq $packages) { throw 'invalid_response' }
                        Resolve-PurviewRecordCollection -Response $packages -AllowNestedResultData -AllowScalarResultData -RecordProperties @(
                            'RulePackageId', 'Id', 'Identity', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId',
                            'Name', 'RuleCollectionName')
                    } else {
                        & $Name @ReadOptions -ErrorAction Stop -ErrorVariable captured
                    }
                }
                finally { foreach ($record in $captured) { $Errors.Add($record) } }
            } $Command $Options $readErrors ${function:Assert-SuccessfulResponse} $GraphWindow)
    } catch { $failure = $_ }

    $notFound = $false
    $invalidResponse = $false
    foreach ($record in $readErrors) {
        $code = Get-UpstreamErrorCode $record
        if ($code -cin @('not_connected', 'access_denied')) { throw $code }
        if ($code -ceq 'not_found') { $notFound = $true }
        if ($code -ceq 'invalid_response') { $invalidResponse = $true }
    }
    if ($null -ne $failure) {
        $code = Get-UpstreamErrorCode $failure
        # Preserve validation failures across wrapped transport errors and subsequent 404s.
        if ($invalidResponse -and $code -cin @('upstream_failed', 'not_found')) { throw 'invalid_response' }
        # The alert getter wraps transport failures as unavailable reports. Preserve
        # that 404 without masking explicit validation failures from other routes.
        if ($notFound -and $failure.FullyQualifiedErrorId -match '^PurviewDlpAlertInsightUnavailable(,|$)') {
            throw 'not_found'
        }
        if ($code -cne 'upstream_failed' -or -not $notFound) { throw $code }
    }
    if ($notFound) {
        if ($null -ne $failure -or $null -eq $PendingNotFound) { throw 'not_found' }
        # A getter can catch a 404 and still supply data. Validate it before reporting the 404.
        $PendingNotFound.Value = $true
    }
    Assert-Operator -AfterRead
    return $result
}

function Invoke-PortalRead {
    param([string]$Operation, [hashtable]$Parameters)

    $command = $operations[$Operation]
    $arguments = @{}
    $offset = 0
    $pageSize = $Parameters.pageSize ?? $Parameters.limit
    if ($Parameters.ContainsKey('policy')) { $arguments.Policy = $Parameters.policy }
    if ($Parameters.ContainsKey('case')) { $arguments.Case = $Parameters.case }
    if ($Parameters.ContainsKey('searchName')) { $arguments.SearchName = $Parameters.searchName }
    if ($Parameters.ContainsKey('action')) { $arguments.Action = $Parameters.action }
    if ($Parameters.ContainsKey('roleType')) { $arguments.RoleType = $Parameters.roleType }
    foreach ($filter in @('regulationName', 'groupName', 'serviceName', 'actionStatus', 'role', 'state', 'mode', 'identity', 'name')) {
        if ($Parameters.ContainsKey($filter)) { $arguments[$filter] = $Parameters[$filter] }
    }
    # Both getters filter the upstream window before local MCP pagination.
    if ($Operation -ceq 'list_compliance_manager_assessments') { $arguments.PageSize = 500 }
    if ($Operation -ceq 'list_compliance_manager_improvement_actions') { $arguments.PageSize = 1000 }
    if ($Parameters.ContainsKey('status')) { $arguments.Status = $Parameters.status }
    if ($Operation -ceq 'list_alert_policies' -and $Parameters.enabledOnly) { $arguments.EnabledOnly = $true }
    if ($Operation -ceq 'list_entra_roles' -and $Parameters.assignedOnly) { $arguments.AssignedOnly = $true }
    if ($Operation -ceq 'list_devices') {
        $arguments.PageIndex = $Parameters.page
        $arguments.PageSize = $Parameters.pageSize
        $arguments.MaxPages = 1
    } elseif ($Operation -ceq 'search_activity_explorer') {
        $arguments.EndTime = [datetime]::UtcNow
        $arguments.StartTime = $arguments.EndTime.AddDays(-$Parameters.days)
        $arguments.PageSize = $Parameters.pageSize
        $arguments.AsPage = $true
    } elseif ($Operation.StartsWith('list_', [StringComparison]::Ordinal)) {
        $offset = if ($Parameters.ContainsKey('limit')) { $Parameters.offset ?? 0 } else { ($Parameters.page - 1) * $pageSize }
    }

    $policyWindow = $Operation -cin @('list_insider_risk_policies', 'list_communication_compliance_policies')
    if ($Operation -ceq 'list_insider_risk_policies') { $arguments.Raw = $true }
    if ($Operation -ceq 'list_communication_compliance_policies') { $arguments.AsPage = $true }
    $pendingNotFound = $false
    $rawAdmin = $Operation -cin @('get_transport_journaling_config', 'list_ediscovery_case_admins')
    if ($rawAdmin) { $arguments.Raw = $true }
    $strictRead = $Operation -cin $metadataLists -or $Operation -cin $strictSummaries
    $readOptions = @{}
    if ($strictRead) { $readOptions.PendingNotFound = [ref]$pendingNotFound }
    if ($Operation -cin $graphLists) {
        $arguments.Raw = $true
        if ($Operation -ceq 'list_service_announcement_messages') {
            $arguments.Top = 50
            $arguments.MaxPages = 10
        }
        $window = @{
            Operation = $Operation
            Project = ${function:ConvertTo-PortalSummary}
            Start = $offset
            End = $offset + $pageSize
            Seen = 0
            Items = [Collections.Generic.List[object]]::new()
        }
        $records = @(Invoke-ReadCommand $command $arguments -GraphWindow $window @readOptions)
        if ($records.Count -ne $window.Seen) { throw 'invalid_response' }
        if ($pendingNotFound) { throw 'not_found' }
        return ,$window.Items.ToArray()
    }
    $records = @(Invoke-ReadCommand $command $arguments @readOptions)
    if ($policyWindow) {
        if ($records.Count -ne 1) { throw 'invalid_response' }
        $window = $records[0]
        if ($Operation -ceq 'list_insider_risk_policies') {
            $total = Get-InsiderRiskPolicyCount $window
            if ($window -is [array]) {
                $records = $window
            } else {
                Assert-SuccessfulResponse $window
                $records = @($window.ResultData ?? $window.value)
            }
            $upstreamTruncated = $total -gt $records.Count
        } else {
            if ($window.Records -isnot [array] -or $window.HasMorePages -isnot [bool]) { throw 'invalid_response' }
            $records = $window.Records
            $upstreamTruncated = $window.HasMorePages
        }
    }
    if ($rawAdmin) {
        if ($records.Count -ne 1) { throw 'invalid_response' }
        $records = Resolve-AdminRead $records[0]
    }
    switch -CaseSensitive ($Operation) {
        'get_compliance_posture' {
            $premium = @(Invoke-ReadCommand 'Get-PurviewComplianceManagerPremiumRegulationSummary')
        }
        'get_tenant_posture' {
            $sharePoint = Invoke-ReadCommand 'Get-PurviewSharePointAipSetting'
            $machines = Invoke-ReadCommand 'Get-PurviewEndpointDlpMachineCount'
            $logs = Invoke-ReadCommand 'Get-PurviewEndpointDlpLogCollectionSetting'
            $ai = Invoke-ReadCommand 'Get-PurviewForAISetting'
        }
    }

    switch -CaseSensitive ($Operation) {
        { $_ -cin @('get_dlp_settings', 'get_records_management_settings', 'get_dlp_alert_insights', 'get_data_connector_status',
                'get_information_barrier_analytics_settings', 'get_compliance_manager_tenant_filters', 'get_insider_risk_settings') -or
            $_ -cin $strictSummaries } {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            $summary = ConvertTo-SettingsSummary $Operation $records[0]
            if ($pendingNotFound) { throw 'not_found' }
            return $summary
        }
        { $_ -cin @('get_tenant_context', 'get_admin_audit_log_config', 'get_organization_config',
                'get_insider_risk_onboarding_checklist', 'get_data_security_overview') } {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            $record = $records[0]
            if (-not ($record -is [Collections.IDictionary] -or ($null -ne $record -and
                        $record.PSObject.BaseObject -is [Management.Automation.PSCustomObject]))) { throw 'invalid_response' }
            if ($Operation -cin @('get_tenant_context', 'get_insider_risk_onboarding_checklist')) {
                Assert-StrictResponse $record
            }
            if ($Operation -ceq 'get_insider_risk_onboarding_checklist') {
                return @{
                    id = Select-BoundedText (,$record.Id)
                    version = Limit-Count $record.Version
                    assignRolesToTeamStatus = Select-BoundedText (,$record.AssignRolesToTeamStatus)
                    reviewUsersStatus = Select-BoundedText (,$record.ReviewUsersStatus)
                    completed = Limit-Flag $record.Completed
                }
            }
            if ($Operation -ceq 'get_data_security_overview') {
                # The getter creates a wrapper even when one of its three routes failed to return an object.
                $clouds = Get-OverviewCollection $record.Raw.OverallProtectionStatus 'Clouds'
                $scans = Get-OverviewCollection $record.Raw.ScanStatus 'Records'
                $workloads = Get-OverviewCollection $record.Raw.SensitiveInformationTypeByWorkload 'Records'
                return @{
                    cloudCount = $clouds.Length
                    totalNotProtectedItemCount = Limit-Count $record.TotalNotProtectedItemCount
                    fullyScannedWorkloadCount = Get-FullyScannedWorkloadCount $scans
                    sensitiveInformationTypeWorkloadCount = $workloads.Length
                }
            }
            if ($Operation -ceq 'get_admin_audit_log_config') {
                return @{
                    unifiedAuditLogIngestionEnabled = Limit-Flag $record.UnifiedAuditLogIngestionEnabled
                    adminAuditLogEnabled = Limit-Flag $record.AdminAuditLogEnabled
                    adminAuditLogAgeLimit = Limit-Text $record.AdminAuditLogAgeLimit
                    logLevel = Limit-Text $record.LogLevel
                }
            }
            if ($Operation -ceq 'get_organization_config') {
                return @{
                    name = Limit-Text $record.Name
                    displayName = Limit-Text $record.DisplayName
                    auditDisabled = Limit-Flag $record.AuditDisabled
                    oauth2ClientProfileEnabled = Limit-Flag $record.OAuth2ClientProfileEnabled
                    mailTipsAllTipsEnabled = Limit-Flag $record.MailTipsAllTipsEnabled
                    defaultPublicFolderAgeLimit = Limit-Text $record.DefaultPublicFolderAgeLimit
                }
            }
            return @{
                environmentName = Limit-Text $record.EnvironmentName
                orgId           = Limit-Text $record.OrgId
                geoRegion       = Limit-Text $record.GeoRegion
                dataCenter      = Limit-Text $record.DataCenter
            }
        }
        { $_ -cin @('get_insider_risk_tenant_status', 'get_communication_compliance_service_settings') } {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            return (ConvertTo-PortalSummary $Operation $records[0])
        }
        'get_audit_status' {
            if ($records.Count -ne 1 -or $records[0] -isnot [bool]) { throw 'invalid_response' }
            return @{ enabled = $records[0] }
        }
        'get_compliance_posture' {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            $score = $records[0].OverallScore.aggregatedScorePercentage
            if ($score -isnot [ValueType] -or $score -is [bool] -or $score -lt 0 -or $score -gt 100 -or
                -not [double]::IsFinite($score -as [double])) { $score = $null }
            $premiumCount = $null
            if ($premium.Count -ne 1 -or $null -eq $premium[0] -or $premium[0] -is [array]) {
                $entries = $premium
                # Unwrap the bridge's result collection, leaving the JSON array's elements intact.
                if ($premium.Count -eq 1 -and $premium[0] -is [array]) { $entries = $premium[0] }
                $premiumCount = 0
                foreach ($entry in $entries) {
                    if ($null -eq $entry) { continue }
                    if ($entry -isnot [Collections.IDictionary] -and
                        $entry.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) {
                        $premiumCount = $null
                        break
                    }
                    $premiumCount++
                }
            } elseif ($premium[0] -is [Collections.IDictionary] -or
                $premium[0].PSObject.BaseObject -is [Management.Automation.PSCustomObject]) {
                $summary = $premium[0]
                $premiumCount = Limit-Count ($summary.PSObject.Properties['count'].Value)
                if ($summary.value -is [array]) { $premiumCount = $summary.value.Count }
                elseif ($null -eq $premiumCount -and $summary.title -is [string]) { $premiumCount = 1 }
            }
            return @{ scorePercentage = $score; premiumRegulationCount = $premiumCount }
        }
        'get_tenant_posture' {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            return @{
                informationProtectionEnabled    = Limit-Flag ($records[0].IsEnabled ?? $records[0].Enabled)
                sharePointAipEnabled            = Limit-Flag $sharePoint.EnableAipIntegration
                sharePointPdfLabelingEnabled     = Limit-Flag $sharePoint.EnableSensitivityLabelForPdf
                endpointDlpMachineCount          = Limit-Count ($machines.PSObject.Properties['count'].Value ?? $machines.Value ?? $machines)
                endpointDlpLogCollectionEnabled = Limit-Flag ($logs.Enabled ?? $logs.IsEnabled ?? $logs.Value ?? $logs)
                purviewForAiEnabled              = Limit-Flag $ai.Enabled
            }
        }
        'search_activity_explorer' {
            if ($records.Count -ne 1 -or $records[0].Records -isnot [array] -or
                $records[0].Records.Count -gt $Parameters.pageSize -or $records[0].HasMorePages -isnot [bool]) {
                throw 'invalid_response'
            }
            $result = $records[0]
            return @{
                items = @($result.Records | ForEach-Object { ConvertTo-PortalSummary $Operation $_ })
                limitReached = $result.HasMorePages -or $result.Records.Count -eq $Parameters.pageSize
            }
        }
        'list_mcas_app_connectors' {
            if ($records.Count -ne 1) { throw 'invalid_response' }
            $envelope = $records[0].Raw
            if ($envelope.data -isnot [array] -or $envelope.hasNext -isnot [bool]) { throw 'invalid_response' }
            $null = Get-JsonCount $envelope.total -Required
            $records = $records[0].Connectors
        }
        'list_journal_rules' {
            if ($records.Count -ne 1 -or $null -eq $records[0]) { throw 'invalid_response' }
            $record = $records[0]
            $hasRulesProperty = if ($record -is [Collections.IDictionary]) {
                $record.Contains('JournalRules')
            } else {
                $record.PSObject.BaseObject -is [Management.Automation.PSCustomObject] -and
                    $null -ne $record.PSObject.Properties['JournalRules']
            }
            if (-not $hasRulesProperty) { throw 'invalid_response' }
            $rules = $record.JournalRules
            if ($null -ne $rules -and $rules -isnot [array]) { throw 'invalid_response' }

            # The getter can normalize a scalar upstream response to an empty rules array.
            $raw = $record.PSObject.Properties['Raw'].Value
            if ($record -is [Collections.IDictionary]) { $raw = $record['Raw'] }
            $rawRules = $null
            if ($raw -is [Collections.IDictionary]) {
                $rawRules = $raw['JournalRules']
            } elseif ($null -ne $raw) {
                $rawRules = $raw.PSObject.Properties['JournalRules'].Value
            }
            if ($null -ne $rawRules -and $rawRules -isnot [Collections.IList] -and
                $rawRules -isnot [Collections.IDictionary] -and
                $rawRules.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) {
                throw 'invalid_response'
            }
            $records = $rules ?? @()
        }
        'list_devices' {
            if ($records.Count -gt $Parameters.pageSize) { throw 'invalid_response' }
        }
        'list_sensitive_information_types' {
            if ($Parameters.ContainsKey('nameContains')) {
                $records = @($records | Where-Object {
                    $name = Select-BoundedText @($_.DisplayName, $_.Name)
                    $name -is [string] -and $name.Contains($Parameters.nameContains, [StringComparison]::OrdinalIgnoreCase)
                })
            }
        }
        'list_alert_policies' {
            if ($Parameters.ContainsKey('severity')) {
                $records = @($records | Where-Object { $_.Severity -is [string] -and $_.Severity -ieq $Parameters.severity })
            }
        }
    }

    if ($policyWindow -or $Operation -cin $validatedPageLists) {
        # Validate every returned row, even when the caller requested a different page.
        $page = @(for ($index = 0; $index -lt $records.Count; $index++) {
            $summary = ConvertTo-PortalSummary $Operation $records[$index]
            if ($index -ge $offset -and $index -lt $offset + $pageSize) { $summary }
        })
        if ($pendingNotFound) { throw 'not_found' }
        if ($policyWindow) {
            return @{
                items = $page
                limitReached = $upstreamTruncated -or $page.Count -eq $pageSize
                upstreamTruncated = $upstreamTruncated
            }
        }
        if ($Operation -ceq 'list_mcas_app_connectors') {
            return @{ items = $page; limitReached = $envelope.hasNext -or $page.Count -eq $pageSize }
        }
        return ,$page
    }
    return ,@(for ($index = $offset; $index -lt [Math]::Min($records.Count, $offset + $pageSize); $index++) {
        ConvertTo-PortalSummary $Operation $records[$index]
    })
}
