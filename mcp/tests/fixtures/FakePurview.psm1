. (Join-Path $PSScriptRoot 'PortalTransport.ps1')

$script:connected = $false
$script:verified = $false
$script:reads = 0
$script:revision = 0

function Write-Marker ($Value) {
    if ($env:TEST_MARKER) { Add-Content -LiteralPath $env:TEST_MARKER -Value $Value }
}

function Connect-PurviewPortal {
    [CmdletBinding()]
    param([Alias('BrowserSignIn')][switch]$Browser, [switch]$PrivateSession, [switch]$SSO, [string]$KeyFilePath, [string]$TenantId)
    if ($TenantId -ne $env:PURVIEW_MCP_TENANT_ID) { throw 'Expected configured tenant' }
    if ($env:PURVIEW_MCP_AUTH -ceq 'sso') {
        if (-not $SSO -or $Browser -or $PrivateSession -or $KeyFilePath) { throw 'Expected dedicated SSO sign-in' }
    } elseif ($Browser) {
        if (-not $PrivateSession) { throw 'Expected private sign-in' }
    } elseif (-not $KeyFilePath) { throw 'Expected passkey sign-in' }
    Write-Marker 'connect'
    Write-Warning 'secret-cookie'
    Write-Information 'secret-cookie' -InformationAction Continue
    'secret-cookie'
    $script:connected = $true
}

function Disconnect-PurviewPortal {
    [CmdletBinding()]
    param()
    Write-Marker 'disconnect'
    $script:connected = $false
    'secret-cookie'
}

function Test-PurviewConnectionRefreshRequired {
    param([switch]$RequireXsrfCookie, $WebSession)
    if ($WebSession -and $env:TEST_RAW_HTTP_JSON) { return $false }
    if (-not $RequireXsrfCookie) { throw 'Expected XSRF check' }
    return $script:reads -eq 1 -and $script:revision -eq 0 -and $env:TEST_CHANGE -in @('refresh', 'refresh-fails') -and
        (Test-MarkerForNextRead)
}

# Set only between direct JSONL requests. The read itself can separately change status.
function Test-MarkerForNextRead {
    return $env:TEST_CHANGE_FILE -and (Test-Path -LiteralPath $env:TEST_CHANGE_FILE)
}

function Update-PurviewConnectionSettings {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Purview function used by the bridge.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates synthetic session state and writes a test receipt.')]
    [CmdletBinding()]
    param()
    Write-Marker 'refresh'
    if ($env:TEST_CHANGE -eq 'refresh-fails') { throw 'fake-secret' }
    $script:revision++
    $script:verified = $false
}

function Get-PurviewConnection {
    [CmdletBinding()]
    param([switch]$Status, [switch]$VerifyIdentity)
    if ($Status -or $VerifyIdentity) {
        if ($VerifyIdentity) {
            Write-Marker 'verify'
            $script:verified = $true
        }
        $current = $script:verified -and -not ($env:TEST_CHANGE -eq 'cookie' -and $script:revision -eq 0 -and (Test-MarkerForNextRead))
        if ($VerifyIdentity -and $env:TEST_CHANGE -eq 'cookie' -and (Test-MarkerForNextRead)) {
            $script:revision++
            $current = $true
        }
        return [pscustomobject]@{
            Connected = $script:connected
            AccountVerification = if ($current -and $env:TEST_CHANGE -ne 'unverified-account') { 'Verified' } else { 'Unknown' }
            ResourceTenantVerification = if ($current -and $env:TEST_CHANGE -ne 'unverified-tenant') { 'Verified' } else { 'Unknown' }
        }
    }
    return [pscustomobject]@{
        Username = if ($env:TEST_CHANGE -eq 'operator') { 'wrong@example.test' } else { $env:PURVIEW_MCP_OPERATOR }
        TenantId = if ($env:TEST_CHANGE -eq 'tenant') { '22222222-2222-2222-2222-222222222222' } else { $env:PURVIEW_MCP_TENANT_ID }
        RefreshedAt = $script:revision
        Cookie = 'secret-cookie'
    }
}

function Invoke-FakeRead ($AdminGetter) {
    Write-Marker 'read'
    $script:reads++
    if ($env:TEST_CHANGE -eq 'during-read') { $script:verified = $false }
    if ($env:TEST_STATUS -and (-not $env:TEST_STATUS_ALTERNATE -or $script:reads % 2 -eq 1)) {
        if ($AdminGetter -and $env:TEST_STATUS -match '^admin(401|403|404)$') {
            try { throw "Purview admin InvokeCommand request failed for ${AdminGetter}. HTTP $($Matches[1])." }
            catch { throw 'fake-secret' }
        }
        if ($env:TEST_STATUS -match '^portal(401|403|404)$') {
            try { throw "Purview portal request failed for GET. HTTP $($Matches[1])." }
            catch { throw 'fake-secret' }
        }
        if ($env:TEST_STATUS -match '^proxy(401|403|404)$') {
            try { throw "Purview apiproxy request failed for GET. HTTP $($Matches[1])." }
            catch { throw 'fake-secret' }
        }
        if ($env:TEST_STATUS -eq 'caught-404') {
            try { throw 'Purview apiproxy request failed for GET. HTTP 404.' } catch { return }
        }
        if ($env:TEST_STATUS -eq '404-then-invalid') {
            try { throw 'Purview apiproxy request failed for GET. HTTP 404.' } catch { $null = $_ }
            throw [Management.Automation.ErrorRecord]::new(
                [InvalidOperationException]::new('fake-secret'), 'PurviewTestResponseInvalid', 'InvalidResult', $null)
        }
        if ($env:TEST_STATUS -eq 'wrapped403') {
            try { throw 'Purview apiproxy request failed for GET. HTTP 403.' } catch { throw 'eDiscovery failed' }
        }
        if ($env:TEST_STATUS -eq 'text') { throw 'fake-secret: HTTP 403.' }
        $failure = [InvalidOperationException]::new('fake-secret')
        $failure.Data['StatusCode'] = [int]$env:TEST_STATUS
        throw $failure
    }
}

function Get-FakeRecord {
    Invoke-FakeRead
    if ($env:TEST_DATA -eq 'empty') { return }
    if ($env:TEST_DATA -eq 'malformed') { return 'fake-secret' }
    if ($env:TEST_DATA -eq 'host-overflow') {
        for ($i = 0; $i -lt 50; $i++) {
            $escaped = [string][char]1 * 500
            [pscustomobject]@{ Id = $escaped; Name = $escaped; Mode = $escaped }
        }
        return
    }
    if ($env:TEST_QUOTE_COUNT) {
        $quoted = '"' * [int]$env:TEST_QUOTE_COUNT
        1..50 | ForEach-Object { [pscustomobject]@{ Id = $quoted; Name = $quoted; Mode = $quoted } }
        return
    }
    if ($env:TEST_DATA -eq 'frame-overflow') {
        for ($i = 0; $i -lt 50; $i++) {
            $wide = [string][char]0x4E00 * 500
            [pscustomobject]@{ Id = $wide; Name = $wide; Mode = $wide }
        }
        return
    }
    [pscustomobject]@{ Id = 'first'; Name = 'x' * 530; Priority = 1; Raw = @{ Cookie = 'secret-cookie' }; Token = 'fake-secret' }
    [pscustomobject]@{ Id = 'second'; Name = 'Type [literal]'; Priority = 2; RetentionDuration = 30 }
}

function Get-FakeRule {
    param([string]$Policy)
    $rules = @(
        [pscustomobject]@{ Name = 'First rule'; RuleId = 'r1'; Id = 'fallback'; PolicyId = 'policy-id'; Mode = 'm' * 530; IsEnabled = $false; Token = 'fake-secret' }
        [pscustomobject]@{ Name = 'Second rule'; RuleId = 'r2'; PolicyId = 'policy-id' }
        [pscustomobject]@{ Name = 'Third rule'; ImmutableIdentity = 'r3'; PolicyGuid = '33333333-3333-3333-3333-333333333333' }
        [pscustomobject]@{
            DisplayName = '  '; Name = ''; UnrestrictedName = 'Rule with blank fields'; RuleId = ''; ExchangeObjectId = 'r4'
            PolicyName = ''; Policy = '  '; PolicyGuid = '33333333-3333-3333-3333-333333333333'
        }
        [pscustomobject]@{ Name = 'Rule without ID'; PolicyId = 'other-policy-id' }
    )
    $rules | Where-Object { -not $Policy -or $Policy -in @($_.PolicyId, $_.PolicyGuid) }
}

function Get-PurviewRetentionRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead
    Get-FakeRule -Policy $Policy
}

function Get-PurviewDlpComplianceRule {
    [CmdletBinding()]
    param([string]$Policy)
    Get-PurviewRetentionRule @PSBoundParameters
}

function Get-PurviewAutoSensitivityLabelRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead 'Get-AutoSensitivityLabelRule'
    Get-FakeRule -Policy $Policy
}

function Get-PurviewAppRetentionRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead 'Get-AppRetentionComplianceRule'
    Get-FakeRule -Policy $Policy
}

function Get-PurviewDlpKeywordDictionary {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-DlpKeywordDictionary'
    [pscustomobject]@{
        Name = 'Dictionary'; DictionaryId = 'dictionary'; KeywordDictionaryId = 'alternate'; Id = 'generic'
        Description = ('d' * 499) + [char]::ConvertFromUtf32(0x1F600); Keywords = @('fake-secret')
    }
    [pscustomobject]@{
        DisplayName = ' '; Name = ''; UnrestrictedName = 'Legacy dictionary'
        DictionaryId = ''; KeywordDictionaryId = 'legacy-dictionary'; Id = 'generic'
    }
    [pscustomobject]@{ Name = 'Exchange dictionary'; Identity = ' '; ExchangeObjectId = 'exchange-dictionary' }
    '{"Name":"sample","ImmutableIdentity":"imm"}' | ConvertFrom-Json
    '{"ImmutableIdentity":"imm"}' | ConvertFrom-Json
}

function Get-FakePolicySummary ($Name) {
    [pscustomobject]@{
        Name = $Name; PolicyId = 'policy'; PolicyGuid = 'other-policy'; Id = 'generic'
        Mode = 'Enforce'; Enabled = $true; Token = 'fake-secret'
    }
    [pscustomobject]@{
        DisplayName = ''; Name = ' '; UnrestrictedName = "Legacy $Name"; Id = ' '; PolicyId = ''
        ExchangeObjectId = 'legacy-policy'; Disabled = $true; RuleId = 'rule'; ScopeId = 'scope'
    }
    [pscustomobject]@{ Name = 'GUID policy'; PolicyId = ' '; PolicyGuid = 'policy-guid'; Id = 'generic' }
    [pscustomobject]@{ Name = 'Immutable policy'; ImmutableIdentity = 'immutable-policy'; SegmentId = 'segment' }
    [pscustomobject]@{ Name = 'No policy ID'; RuleId = 'rule'; ScopeId = 'scope'; SegmentId = 'segment'; SenseMachineId = 'machine' }
}

function Get-PurviewAppRetentionPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    Get-FakePolicySummary 'App retention'
}

function Get-PurviewHoldCompliancePolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-HoldCompliancePolicy'
    Get-FakePolicySummary 'Hold compliance'
}

function Get-PurviewSupervisoryReviewPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-SupervisoryReviewPolicyV2'
    Get-FakePolicySummary 'Supervisory review'
}

function Get-PurviewSupervisoryReviewRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead 'Get-SupervisoryReviewRule'
    Get-FakeRule -Policy $Policy | ForEach-Object {
        if ($_.RuleId -eq 'r1') {
            $_ | Add-Member -NotePropertyName Enabled -NotePropertyValue ' '
            $_.IsEnabled = $true
        }
        $_
    }
}

function Get-PurviewRetentionEvent {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    [pscustomobject]@{
        id = 'event-1'; displayName = 'Contract expired'; eventType = 'Contract'
        eventStatus = 'Completed'; Created = '  '; createdDateTime = '2026-12-01T12:00:00Z'; AssetIds = @('fake-secret')
    }
    [pscustomobject]@{
        id = 'event-2'; Name = 'Warranty expired'; Created = @(); CreatedDateTime = '2026-12-02T12:00:00Z'
    }
}

function Get-PurviewFilePlanPropertyDepartment {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-FilePlanPropertyDepartment'
    [pscustomobject]@{ Name = 'Finance'; ExchangeObjectId = 'department-1'; Description = 'd' * 530; Raw = 'fake-secret' }
}

function Get-PurviewEntraRole {
    [CmdletBinding()]
    param([switch]$AssignedOnly)
    Invoke-FakeRead
    if ($env:TEST_ENTRA_ROLE_SUMMARY_JSON) {
        return ($env:TEST_ENTRA_ROLE_SUMMARY_JSON | ConvertFrom-Json -Depth 50)
    }
    $raw = if ($env:TEST_ENTRA_ROLE_RAW_JSON) {
        $env:TEST_ENTRA_ROLE_RAW_JSON | ConvertFrom-Json -Depth 50
    } else {
        @{
            Name = 'Audit reader'; Id = 'role-1'; TemplateId = 'template-1'; Description = 'Reads audit data'
            Users = @(@{ Id = 'private-user-id'; UserName = 'private-member@example.test' })
        }
    }
    if (-not $AssignedOnly -and -not $env:TEST_ENTRA_ROLE_RAW_JSON) {
        [pscustomobject]@{
            DisplayName = 'Unassigned role'; Id = $null; TemplateId = 'template-0'; IsAssigned = $false; MemberCount = 0
        }
    }
    # Mirror the getter's casts and membership normalization, including its treatment of scalar users.
    $members = @($raw.Users | Where-Object { $null -ne $_ } | ForEach-Object {
        [pscustomobject]@{ UserId = [string]$_.Id; UserName = [string]$_.UserName }
    })
    if ($AssignedOnly -and $members.Count -eq 0) { return }
    [pscustomobject]@{
        DisplayName = [string]$raw.Name; Id = [string]$raw.Id; TemplateId = ([string]$raw.TemplateId).Trim()
        IsAssigned = $members.Count -gt 0; MemberCount = $members.Count; Description = [string]$raw.Description
        Members = $members; MemberNames = @($members.UserName); Raw = $raw
    }
}


function Get-PurviewRoleGroup {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    [pscustomobject]@{
        Name = 'Role group'; RoleGroupId = ' '; RoleId = 'role'; IsBuiltIn = $true
        IsEnabled = $false; Enabled = $true; RoleCount = 0; RoleNames = @('fake-secret')
    }
    [pscustomobject]@{
        Name = ' '; UnrestrictedName = 'Legacy role group'; RoleGroupId = 'legacy-role'; RoleId = ''
        Enabled = 'True'; RoleNames = @('Reader', 'Auditor')
    }
    [pscustomobject]@{ Name = 'Missing roles'; RoleNames = $null }
    [pscustomobject]@{ Name = 'Absent roles' }
}

function Get-PurviewTenantContext {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    if ($env:TEST_DATA -eq 'empty') { return }
    if ($env:TEST_DATA -eq 'malformed') { return 'fake-secret' }
    if ($env:TEST_TENANT_CONTEXT_JSON) {
        return ($env:TEST_TENANT_CONTEXT_JSON | ConvertFrom-Json -Depth 50)
    }
    [pscustomobject]@{
        EnvironmentName = 'Production'; OrgId = [guid]'11111111-1111-1111-1111-111111111111'
        GeoRegion = 'NAM'; DataCenter = 'dc'; Token = 'fake-secret'
    }
}

function Get-PurviewAuditLogRetentionPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-UnifiedAuditLogRetentionPolicy'
    [pscustomobject]@{ Name = 'Audit policy'; Id = 'audit'; RetentionDuration = 'd' * 530; Priority = '7'; Disabled = $true; Mode = 'fake-secret' }
    [pscustomobject]@{ UnrestrictedName = 'Legacy audit'; ExchangeObjectId = [guid]'44444444-4444-4444-4444-444444444444' }
}

function Get-PurviewComplianceSearch {
    [CmdletBinding()]
    param([string]$Case)
    Invoke-FakeRead 'Get-ComplianceSearch'
    if (-not $Case) { [pscustomobject]@{ Name = 'Other search'; Case = 'Other case' } }
    if (-not $Case -or $Case -eq 'Requested case') {
        [pscustomobject]@{
            Name = 'Requested search'; SearchId = 'search'; Case = 'Requested case'; Status = 's' * 530
            CreatedDateTime = '2025-01-01T01:00:00+01:00'; ContentMatchQuery = 'fake-secret'
        }
        [pscustomobject]@{ Id = ''; Name = ' '; UnrestrictedName = 'Legacy search'; ExchangeObjectId = 'legacy-search'; Case = 'Requested case' }
    }
}

function Get-PurviewComplianceSearchAction {
    [CmdletBinding()]
    param([string]$SearchName, [string]$Action)
    Invoke-FakeRead 'Get-ComplianceSearchAction'
    if (-not $SearchName) { [pscustomobject]@{ Name = 'Other export'; SearchName = 'Other search'; Action = 'Export' } }
    if ((-not $SearchName -or $SearchName -eq 'Requested search') -and (-not $Action -or $Action -eq 'Preview')) {
        [pscustomobject]@{ Name = 'Preview'; SearchName = 'Requested search'; Action = 'Preview' }
    }
    if ((-not $SearchName -or $SearchName -eq 'Requested search') -and (-not $Action -or $Action -eq 'Export')) {
        [pscustomobject]@{
            Name = 'Export'; ActionId = 'export'; SearchName = 'Requested search'; Action = 'Export'
            Status = 's' * 530; CreatedTime = '2025-01-01Z'; Results = 'fake-secret'
        }
        [pscustomobject]@{
            UnrestrictedName = 'Legacy export'; ExchangeObjectId = 'legacy-export'; SearchName = 'Requested search'; ActionType = 'Export'
        }
    }
}

function Get-PurviewComplianceCase {
    [CmdletBinding()]
    param([string]$Status)
    Invoke-FakeRead 'Get-ComplianceCase'
    if (-not $Status -or $Status -eq 'Closed') { [pscustomobject]@{ Name = 'Closed case'; Status = 'Closed' } }
    if (-not $Status -or $Status -eq 'Active') {
        [pscustomobject]@{
            Name = 'Requested case'; CaseId = 'case'; Status = 'Active'; CaseType = 'c' * 530
            CreatedDateTime = '2025-01-01Z'; CreatedTime = '2026-01-01Z'; Members = 'fake-secret'
        }
        [pscustomobject]@{ UnrestrictedName = 'Legacy case'; ExchangeObjectId = 'legacy-case'; Status = 'Active' }
    }
}

function Search-PurviewActivityExplorer {
    [CmdletBinding()]
    param([datetime]$StartTime, [datetime]$EndTime, [int]$PageSize, [switch]$AsPage)
    Invoke-FakeRead
    if (-not $AsPage -or ($EndTime - $StartTime).TotalDays -notin 1..30 -or $PageSize -notin 1..50) { throw 'Unbounded search' }
    [pscustomobject]@{
        Records = @([pscustomobject]@{ Activity = 'Copy'; Happened = [datetime]'2025-01-01Z'; User = 'fake-secret' })
        HasMorePages = $true
        NextPageParameters = @{ WaterMark = 'fake-secret' }
    }
}

function Get-PurviewComplianceManagerOverview {
    [CmdletBinding()]param()
    Invoke-FakeRead
    [pscustomobject]@{ OverallScore = [pscustomobject]@{ aggregatedScorePercentage = 55.34 }; UserInfo = 'fake-secret' }
}
# Exercise the public getters and their parsers against synthetic transport responses.
foreach ($file in 'DomainRecords', 'AuditSearch', 'Get-PurviewDevice', 'Get-PurviewAlertPolicy', 'Get-PurviewAdaptiveScope', 'Get-PurviewInformationBarrierPolicy', 'Get-PurviewInformationBarrierSegment', 'Get-PurviewDlpSensitiveInformationType', 'ComplianceAdmin', 'EndpointDlp', 'Get-PurviewDeviceConfigurationPolicy',
    'Get-PurviewRoleDefinition', 'Get-PurviewDeviceHealth', 'Get-PurviewFilePlanPropertyAuthority',
    'Get-PurviewFilePlanPropertyCategory', 'Get-PurviewFilePlanPropertyCitation',
    'Get-PurviewFilePlanPropertyReferenceId', 'Get-PurviewFilePlanPropertySubCategory',
    'Get-PurviewProtectionCompliancePolicy', 'Get-PurviewInsiderRiskTag',
    'Get-PurviewAuditOverview', 'Get-PurviewAdminAuditLogConfig', 'Get-PurviewAuditStatus', 'Get-PurviewAuditSearchResult',
    'Get-PurviewCommunicationComplianceOverview', 'Get-PurviewCommunicationCompliancePolicy',
    'Get-PurviewCommunicationComplianceNoticeTemplate', 'Test-PurviewCommunicationComplianceCapability',
    'Get-PurviewSubscribedSku', 'Get-PurviewDirectoryRole', 'Get-PurviewServiceAnnouncementMessage',
    'Get-PurviewConditionalAccessPolicy', 'Get-PurviewMcasAppConnector',
    'Get-PurviewCommunicationComplianceServiceSetting', 'Get-PurviewDataConnector', 'Get-PurviewAdministrativeUnit', 'Get-PurviewOcrSetting',
    'Get-PurviewCommunicationComplianceSetting', 'Get-PurviewInformationBarrierAnalyticsSetting',
    'Get-PurviewComplianceManagerTenantFilter', 'Get-PurviewDlpSensitiveInformationTypeRulePackage',
    'Get-PurviewInsiderRiskSetting', 'Get-PurviewInsiderRiskTenantStatus',
    'Get-PurviewTransportJournalingConfig', 'Get-PurviewEDiscoveryCaseAdmin',
    'Get-PurviewInsiderRiskActivityAggregate', 'Get-PurviewInsiderRiskAgentRiskAggregate',
    'Get-PurviewInsiderRiskCloudAppStatus', 'Get-PurviewInsiderRiskIndicatorLimit',
    'Get-PurviewInsiderRiskCustomIndicator', 'Get-PurviewInsiderRiskPolicy',
    'Get-PurviewDlpSetting', 'Get-PurviewRecordsManagementSetting', 'Get-PurviewDlpAlertInsight', 'Get-PurviewDataConnectorStatus') {
    . (Join-Path $PSScriptRoot "$file.ps1")
}

function Get-PurviewAccount { [pscustomobject]@{ TenantProperties = @{ displayName = 'fake-secret' } } }
function Get-PurviewPageHeader { @{} }
function Get-PurviewPortalRequestHeader { @{} }

$script:responses = @{
    GetPurviewDevice = '[]'
    GetProtectionAlert = '{"ResultData":[{"Name":"Disabled","Severity":"High","Disabled":true},{"Name":"Low","Severity":"Low","Disabled":false},{"Name":"High","Severity":"High","Disabled":false}]}'
    GetPurviewAdaptiveScope = '{"ResultData":[{"Name":"Scope","Id":"scope"}]}'
    GetPurviewInformationBarrierPolicy = '{"ResultData":[{"Name":"Policy","Id":"policy"}]}'
    GetPurviewInformationBarrierSegment = '{"ResultData":[{"Name":"Segment","Id":"segment"}]}'
    GetDlpSensitiveInformationType = '{"ResultData":[{"Name":"First"},{"DisplayName":" ","Name":"Type [literal]","Id":"second"}]}'
    GetPurviewRoleDefinition = '[{"DisplayName":"Case Management","RoleIdentifier":{"RoleId":"r1","Name":"CaseManagement","RoleType":"RBACRole"},"IsEnabled":true,"IsBuiltIn":true,"Description":"fake-secret","RolePermissions":{"AllowedResourceActions":["fake-secret"]}},{"RoleIdentifier":{"Name":"Pilot"},"IsEnabled":false,"IsBuiltIn":false}]'
    'Get-FilePlanPropertyAuthority' = '{"value":[{"Guid":"a1","Name":"Regulator","ReadOnly":false,"PropertyType":"Authority","Description":"fake-secret"},{"UnrestrictedName":"Pilot"}]}'
    'Get-FilePlanPropertyCategory' = '{"value":[{"Id":"c1","DisplayName":"Contracts","ReadOnly":true,"PropertyType":"Category","CreatedBy":"fake-secret"},{"Name":" ","UnrestrictedName":"Pilot"}]}'
    'Get-FilePlanPropertyCitation' = '{"value":[{"Identity":"law1","Name":"Statute","ReadOnly":false,"PropertyType":"Citation","CitationJurisdiction":"US","CitationUrl":"fake-secret"},{"UnrestrictedName":"Pilot"}]}'
    GetPurviewDeviceUpdatedCountLast1Day = '{"Count":0,"Device":"fake-secret"}'
    GetPurviewDeviceCountLast1Day = '{"Count":1,"TenantId":"fake-secret"}'
    GetPurviewDeviceCountLast3Day = '{"Count":3}'
    GetPurviewDeviceCountLast7Day = '{"Count":7}'
    GetPurviewDeviceCountLast30Day = '{"Count":30}'
    GetAdminAuditLogConfig = '{"UnifiedAuditLogIngestionEnabled":true,"UnifiedAuditLogFirstOptInDate":null,"AdminAuditLogEnabled":false,"AdminAuditLogAgeLimit":"90.00:00:00","LogLevel":"None","AdminAuditLogCmdlets":["fake-secret"]}'
    GetAuditEnabled = 'false'
    GetAuditLogSearch = '{"pageResult":[{"SearchUser":"fake-secret","Operation":"fake-secret"}],"totalCount":2,"continuationToken":"fake-secret"}'
    GetCommunicationComplianceServiceSetting = '{"Id":"service-settings","IsMaintenanceMode":false,"ShouldRedirectToCcs":true}'
    GetCommunicationCompliancePolicy = '{"value":[{"Id":"system","IsSystemPolicy":true,"Reviewers":["fake-secret"]},{"Id":"custom","IsSystemPolicy":false}]}'
    GetCommunicationComplianceNoticeTemplate = '{"value":[{"Id":"notice","Name":"Escalation","CreatedDateTime":"2026-05-30T09:27:08+02:00","LastModifiedDateTime":"2026-06-01T00:00:00Z","Description":"fake-secret","Subject":"fake-secret","Body":"fake-secret","Html":"fake-secret","Email":"fake-secret"},{"Name":"Pilot"}]}'
    GetProtectionCompliancePolicy = '{"ResultData":[{"PolicyId":"p1","Name":"Protection","Mode":"Enforce","Enabled":false,"Comment":"fake-secret","Workload":["fake-secret"]},{"Name":"Pilot"}]}'
    GetInsiderRiskTag = '{"ResultData":[{"Id":"t1","Name":"Review","TagType":"Custom","Category":"Case","Users":["fake-secret"],"Members":["fake-secret"],"Raw":"fake-secret"},{"Name":"Pilot"}]}'
    'Get-FilePlanPropertyReferenceId' = '{"value":[{"Id":"ref1","Name":"Record","ReadOnly":true,"PropertyType":"ReferenceId","UpdatedBy":"fake-secret"},{"UnrestrictedName":"Pilot"}]}'
    'Get-FilePlanPropertySubCategory' = '{"value":[{"Guid":"sc1","DisplayName":"Invoices","ReadOnly":false,"PropertyType":"SubCategory","Description":"fake-secret"},{"UnrestrictedName":"Pilot"}]}'
    TestCommunicationComplianceCapability = '{"CBACCheckResult":true,"CheckAll":false,"ResultDetails":"fake-secret"}'
    GetPurviewDataConnectorCatalog = '{"Results":[{"Name":"chat","DisplayName":"Chat","Category":"Messages","Publisher":"Example","IsBuiltIn":true,"IsInPreview":false,"Description":"fake-secret","SignInLink":"fake-secret"},{"Name":"partner","IsBuiltIn":false,"IsInPreview":true}]}'
    GetPurviewSubscribedSku = '{"value":[{"id":"s1","skuId":"sku","skuPartNumber":"P1","capabilityStatus":"Enabled","consumedUnits":0,"prepaidUnits":{"enabled":15},"appliesTo":"User","servicePlans":["fake-secret"]},{"skuPartNumber":"P2"}]}'
    GetPurviewDirectoryRole = '{"value":[{"id":"d1","displayName":"Reader","roleTemplateId":"template","description":"fake-secret"},{"displayName":"Writer"}]}'
    GetPurviewServiceAnnouncementMessage = '{"value":[{"id":"m1","title":"Update","category":"planForChange","severity":"normal","isMajorChange":false,"startDateTime":"2026-01-01T12:00:00+01:00","lastModifiedDateTime":"2026-01-02T00:00:00Z","body":{"content":"fake-secret"},"details":["fake-secret"],"tags":["fake-secret"],"viewPoint":"fake-secret"},{"title":"News"}]}'
    GetPurviewConditionalAccessPolicy = '{"value":[{"id":"p1","displayName":"Require MFA","state":"enabled","createdDateTime":"2026-01-01T12:00:00+01:00","modifiedDateTime":"2026-01-02T00:00:00Z","conditions":{"users":["fake-secret"]},"grantControls":"fake-secret","sessionControls":"fake-secret"},{"displayName":"Pilot"}]}'
    GetPurviewMcasAppConnector = '{"data":[{"id":"c1","name":"Cloud","status":"Connected","appId":42,"credentials":"fake-secret","tenantToken":"fake-secret","raw":"fake-secret"},{"name":"Other","status":null,"appId":null}],"hasNext":false,"total":2}'
    GetPurviewAdministrativeUnit = '{"value":[{"id":"au-1","displayName":"East","membershipType":"Assigned","visibility":"Public","isMemberManagementRestricted":false,"description":"fake-secret","membershipRule":"fake-secret"},{"displayName":"West","isMemberManagementRestricted":true}]}'
    GetPurviewOcrConfiguration = '{"ResultData":[{"Mode":"Enable","Enabled":true,"IsOcrUsageBlocked":false,"OcrEstimationState":"NotStarted","DistributionStatus":"Pending","DistributionSyncStatus":null,"PolicyCategory":"fake-secret","Scope":"fake-secret"}]}'

    GetCommunicationCompliancePrivacySetting = '{"SettingType":"Privacy","Id":"privacy","CreatedDateTime":"2026-01-01T12:00:00+01:00","LastModifiedDateTime":"2026-01-02T00:00:00Z","Value":"{\"user\":\"fake-secret\"}","SecondaryKey":"fake-secret"}'
    GetCommunicationComplianceCrossPolicyRemediationSetting = '{"SettingType":"CrossPolicyRemediation","Id":"remediation"}'
    GetCommunicationCompliancePolicyMatchPreservationSetting = '{"SettingType":"PolicyMatchPreservation"}'
    GetPurviewInformationBarrierAnalyticsSetting = '{"ResultData":[{"TenantId":"fake-secret","TenantSettings":"{\"IsRiskSpotlightingAnalyticsEnabled\":false}"}]}'
    GetComplianceManagerTenantFilters = '{"allEligibleFilters":{"service":["fake-secret"],"fake-secret":[{"user":"fake-secret"},{}]},"tenant":"fake-secret"}'
    GetPurviewInsiderRiskTenantStatus = '{"isComplianceOnboarded":true,"isMdatpOnboarded":false,"complianceAlertsSharing":true,"supportedMachinesCount":14,"totalMachinesCount":125}'
    GetPurviewInsiderRiskMcasEnabled = '{"value":false}'
    'Get-TransportConfig' = '{"value":[{"VoicemailJournalingEnabled":false,"JournalingReportNdrTo":"fake-secret@example.test","Domain":"fake-secret"}]}'
    'Get-eDiscoveryCaseAdmin' = '{"value":[{"Id":"a1","UserPrincipalName":"fake-secret@example.test","DisplayName":"fake-secret","RoleName":"Case Admin","Type":"User"},{"User":"fake-secret@other.test"}]}'
    GetPurviewInsiderRiskActivityAggregate = '{"sensitiveLabeledAggregates":[{"file":"fake-secret"},{"user":"fake-secret"}]}'
    GetPurviewInsiderRiskAgentRiskAggregate = '{"agentRiskLevelAggregates":[{"agent":"fake-secret"}]}'
    GetPurviewInsiderRiskIndicatorLimit = '{"variantLimits":{"overallDefLimit":100}}'
    GetPurviewInsiderRiskCustomIndicator = '{"value":[{"id":"fake-secret"}]}'
    GetInsiderRiskPolicy = '{"ResultData":[{"Id":"policy-1","Name":"Policy"}]}'
    'Get-DlpSensitiveInformationTypeRulePackage' = '{"value":[{"Identity":null,"Name":"","RuleCollectionName":"Microsoft Rule Package","Publisher":"Microsoft Corporation","IsDefault":true},{"Identity":"custom","Name":"Custom","Version":"1.2","RulePackId":"pack-2","IsDefault":false}]}'
    'Get-DeviceConfigurationPolicy' = '{"value":[{"Id":"config-1","Name":"Default"},{"Identity":"config-2","Name":"Pilot","Mode":"Enable","Enabled":false,"Comment":"fake-secret"}]}'
    GetDlpSetting = '{"ResultData":[{"EndpointDlpGlobalSettingsPsws":[{"Setting":"AdvancedClassificationEnabled","Value":"true"},{"Setting":"AuditFileActivity","Value":false},{"Setting":"DailyBandwidthLimitInMB","Value":"42"},{"Setting":"PathExclusion","Value":"fake-secret"}],"DlpPrinterGroupsPsws":[{"groupName":"fake-secret","printers":[]}]}]}'
    GetRecordsManagementAdvancedRecordVersioningDisabled = '{"value":"false"}'
    GetRecordsManagementAllowKeepLabelDeletionSharePoint = '{"value":false}'
    GetRecordsManagementAllowKeepLabelDeletionOneDrive = '{"value":true}'
    GetRecordsManagementMetadataEditBlockingEnabled = '{"value":"true"}'
    GetDlpAlertAgentPolicyInsight = '{"ResultData":[{"StartTime":"2026-05-23T00:00:00Z","EndTime":"2026-05-30T00:00:00Z","FullFileEvidenceSettings":"fake-secret","Policies":[{"PolicyName":"fake-secret","AlertsGenerated":3,"Rules":[{},{}]}]}]}'
    GetPurviewDataConnectorTenantLicense = '{"License":"fake-secret"}'
    GetPurviewDataConnectorProvisioningInfo = '{"Results":{"CanUseConnectorService":true,"HasStorageAccount":false,"AlreadyInUseJobNames":{"fake-secret":[]}}}'
    GetPurviewDataConnectorLicenseStatus = '{"Results":true}'
    GetPurviewDataConnectorJob = '{"Results":[{"Name":"fake-secret"}]}'
}
if ($env:TEST_WIRE_JSON) {
    $script:wire = ConvertFrom-Json $env:TEST_WIRE_JSON -NoEnumerate -DateKind String
    $script:wireIndex = 0
}

function Get-FakeResponse ($Name, $DateKind = 'String') {
    if ($Name -ceq $env:TEST_WIRE_ROUTE) {
        $response = $script:wire[$script:wireIndex++]
        if ($DateKind -eq 'String') { return ,$response }
        $json = ConvertTo-Json -InputObject $response -Depth 50 -Compress
        return ,(ConvertFrom-Json -InputObject $json -NoEnumerate -DateKind Default)
    }
    if ($env:TEST_EMPTY_CONNECTORS -and $Name -like 'GetPurviewDataConnector*') { return [pscustomobject]@{} }
    ConvertFrom-Json $script:responses[$Name] -DateKind $DateKind
}

function Invoke-PurviewAdminApiCommand ($CmdletName) {
    Invoke-FakeRead $CmdletName
    $response = Get-FakeResponse $CmdletName
    if ($CmdletName -eq 'Get-DlpSensitiveInformationTypeRulePackage' -and $CmdletName -ne $env:TEST_WIRE_ROUTE) {
        $xml = '<RulePackage>' + ('fake-secret' * 100000) + '</RulePackage>'
        $response.value[0] | Add-Member RuleCollection $xml
        $response.value[0] | Add-Member SerializedClassificationRuleCollection $xml
    }
    return ,$response
}

function Invoke-PurviewPortalRequest {
    [CmdletBinding()]
    param($Path, $Method, $Headers, $TenantId, [switch]$RawResponse, [switch]$RequireJsonObject)
    Invoke-FakeRead
    if ($env:TEST_ADMIN_AUDIT_LOG_CONFIG_JSON) { return ($env:TEST_ADMIN_AUDIT_LOG_CONFIG_JSON | ConvertFrom-Json -Depth 50) }
    $response = Get-FakeResponse $Path
    if ($RequireJsonObject -and $response.PSObject.BaseObject -isnot [Management.Automation.PSCustomObject]) {
        throw 'Expected a JSON object.'
    }
    $json = ConvertTo-Json -InputObject $response -Depth 50 -Compress
    ConvertFrom-Json -InputObject $json
}

function Get-PurviewRegisteredRoute ($Name) {
    if ($Name -ceq 'GetAuditLogSearch') {
        return [pscustomobject]@{ surface = 'Proxy'; method = 'GET'; stable = $true; path = '/adtsch/AuditLogSearch?pageSize={PageSize}' }
    }
    if ($Name -ceq 'GetAdminAuditLogConfig') {
        return [pscustomobject]@{ surface = 'Portal'; method = 'Get'; stable = $true; path = $Name }
    }
    if ($Name -eq 'GetPurviewRoleDefinition') {
        return [pscustomobject]@{ surface = 'Proxy'; method = 'POST'; stable = $true; path = $Name; body = @{ Version = '1' } }
    }
    if ($script:responses.ContainsKey($Name)) {
        return [pscustomobject]@{ surface = 'Proxy'; method = 'GET'; stable = $true; path = $Name }
    }
    if ($Name -cne 'GetComplianceManagerPremiumRegulationSummary') { throw 'Unexpected fixture route' }
    return [pscustomobject]@{ surface = 'Proxy'; method = 'Get'; stable = $true
        path = '/cpm/v1.0/Regulations/PremiumRegulationSummary' }
}

function Invoke-PurviewSessionWebRequest {
    param($Request)
    if ($Request.Uri -cne 'https://purview.microsoft.com/apiproxy/msgraph/v1.0/directory/administrativeUnits?$skiptoken=fake-secret') {
        throw 'Unexpected continuation'
    }
    [pscustomobject]@{ StatusCode = [int]$env:TEST_GRAPH_STATUS }
}

function Invoke-PurviewProxyRequest {
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param([Parameter(Mandatory, ParameterSetName = 'Path')][string]$Path,
        [Parameter(Mandatory, ParameterSetName = 'Uri')][string]$Uri,
        $Method, $Headers, $TenantId, $Body, $ContentType, [switch]$RawResponse, [switch]$GraphContinuation,
        [switch]$PreserveJsonArray, [switch]$PreserveJsonDateStrings, [switch]$ValidateJsonMemberNames, $OpaqueJsonProperty, [ref]$ParsedJsonContent,
        [switch]$RequireHttp200, [string]$ExpectedProxyGetUri)
    if ($GraphContinuation) {
        $response = Invoke-PurviewSessionWebRequest -Request @{ Uri = $Uri }
        if ($env:TEST_GRAPH_INVALID_NEXT_LINK) {
            # Exercise the getter's link validator after the bridge recorded the HTTP status.
            return [pscustomobject]@{ value = @(); '@odata.nextLink' = 'fake-secret' }
        }
        if ($response.StatusCode -ne 200) { throw 'Purview Graph continuation request failed.' }
        return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'next'; isMemberManagementRestricted = $true }) }
    }
    $route = ($Path -split '\?')[0]
    if ($route -ceq '/adtsch/AuditLogSearch') {
        if ($ExpectedProxyGetUri -cne "https://purview.microsoft.com/apiproxy$Path") { throw 'Unexpected history destination' }
        $route = 'GetAuditLogSearch'
    }
    if ($route -ceq 'GetDlpSetting' -and -not $RequireHttp200) { throw 'GetDlpSetting must require HTTP 200' }
    if ($route -ceq 'GetPurviewDevice') {
        Invoke-FakeRead
        if ($Path -notmatch 'pageSize=([0-9]+)&pageIndex=([0-9]+)$' -or [int]$Matches[1] -notin 1..50) { throw 'Unbounded device request' }
        if ($env:TEST_WIRE_ROUTE -ceq $route) {
            $wirePage = Get-FakeResponse $route
            $json = ConvertTo-Json -InputObject $wirePage -Depth 50 -Compress
            if ($ParsedJsonContent) { $ParsedJsonContent.Value = $json }
            return ,(ConvertFrom-Json -InputObject $json -NoEnumerate -DateKind Default)
        }
        return [pscustomobject]@{ ComputerDnsName = "device-$($Matches[2])"; SenseMachineId = 'device-id'; LastSeen = [datetime]'2025-01-01Z' }
    }
    if ($script:responses.ContainsKey($route)) {
        if ($route -in 'GetProtectionAlert', 'GetPurviewAdaptiveScope', 'GetPurviewInformationBarrierPolicy',
            'GetPurviewInformationBarrierSegment', 'GetDlpSensitiveInformationType', 'GetDlpSetting', 'GetDlpAlertAgentPolicyInsight', 'GetRecordsManagementAdvancedRecordVersioningDisabled',
            'GetCommunicationComplianceServiceSetting', 'GetPurviewDataConnectorCatalog', 'GetPurviewAdministrativeUnit',
            'GetPurviewSubscribedSku', 'GetPurviewDirectoryRole', 'GetPurviewServiceAnnouncementMessage',
            'GetPurviewConditionalAccessPolicy', 'GetPurviewMcasAppConnector',
            'GetPurviewInsiderRiskActivityAggregate', 'GetPurviewInsiderRiskAgentRiskAggregate',
            'GetPurviewRoleDefinition', 'GetPurviewDeviceUpdatedCountLast1Day', 'GetProtectionCompliancePolicy', 'GetInsiderRiskTag',
            'GetPurviewOcrConfiguration', 'GetPurviewInformationBarrierAnalyticsSetting',
            'GetComplianceManagerTenantFilters', 'GetPurviewInsiderRiskTenantStatus', 'GetPurviewDataConnectorTenantLicense') { Invoke-FakeRead }
        if ($route -in 'GetCommunicationCompliancePrivacySetting', 'GetCommunicationComplianceNoticeTemplate', 'GetAuditEnabled' -and
            (Get-PSCallStack).Command -notcontains 'Get-PurviewCommunicationComplianceOverview' -and
            (Get-PSCallStack).Command -notcontains 'Get-PurviewAuditOverview') { Invoke-FakeRead }
        if ($route -eq 'GetPurviewInsiderRiskIndicatorLimit' -and (Get-PSCallStack).Command -notcontains 'Get-PurviewInsiderRiskSetting') {
            Invoke-FakeRead
        }
        $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
        $response = Get-FakeResponse $route $dateKind
        if ($PreserveJsonArray) { return ,$response }
        return $response
    }
    if ($Path -cne '/cpm/v1.0/Regulations/PremiumRegulationSummary' -or $Method -cne 'Get' -or
        $TenantId -ne $env:PURVIEW_MCP_TENANT_ID -or $RawResponse) { throw 'Unexpected fixture request' }
    $json = $env:TEST_PREMIUM_RESPONSE_JSON ?? '{"count":3}'
    $response = ConvertFrom-Json -InputObject $json -NoEnumerate:$PreserveJsonArray
    if ($PreserveJsonArray -and $response -is [array]) { return ,$response }
    return $response
}

. (Join-Path $PSScriptRoot 'Get-PurviewComplianceManagerPremiumRegulationSummary.ps1')
function Get-PurviewInformationProtectionTenantInfo { [CmdletBinding()]param(); Invoke-FakeRead; [pscustomobject]@{ enabled = $true } }
function Get-PurviewSharePointAipSetting { [CmdletBinding()]param(); [pscustomobject]@{ EnableAipIntegration = $true; EnableSensitivityLabelForPdf = $false } }
function Get-PurviewEndpointDlpMachineCount { [CmdletBinding()]param(); 42 }
function Get-PurviewEndpointDlpLogCollectionSetting { [CmdletBinding()]param(); [pscustomobject]@{ enabled = $false } }
function Get-PurviewForAISetting { [CmdletBinding()]param(); [pscustomobject]@{ enabled = $true; Token = 'fake-secret' } }

foreach ($noun in @(
    'SensitivityLabel', 'SensitivityLabelPolicy', 'AutoSensitivityLabelPolicy', 'RetentionLabel',
    'RetentionPolicy', 'RetentionLabelPolicy', 'DlpCompliancePolicy',
    'InsiderRiskIndicatorProfile',
    'TrainableClassifier', 'EDiscoveryCase'
)) {
    Set-Item -Path "Function:Get-Purview$noun" -Value { [CmdletBinding()]param(); Get-FakeRecord }
}

function Get-PurviewExchangeRetentionPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-RetentionPolicy'
    [pscustomobject]@{
        Name = 'Exchange policy'; PolicyId = 'policy-id'; PolicyGuid = 'lower-priority-guid'; Id = 'lower-priority-id'
        IsDefault = 'True'; RetentionPolicyTagLinks = @('fake-secret', $null, 'tag-id'); Mode = 'Enforce'; Enabled = $true
    }
    [pscustomobject]@{
        Name = 'GUID policy'; PolicyId = ' '; PolicyGuid = [guid]'33333333-3333-3333-3333-333333333333'
        IsDefault = $false; RetentionPolicyTagLinks = @()
    }
    @{ Name = 'Unrelated IDs'; ScopeId = 'scope-id'; RuleId = 'rule-id'; RetentionPolicyTagLinks = $null }
    [pscustomobject]@{ Name = 'Missing tag links'; PolicyId = ''; ExchangeObjectId = 'exchange-id' }
    [pscustomobject]@{ Name = 'Boolean tag links'; RetentionPolicyTagLinks = $false }
    [pscustomobject]@{ Name = 'Numeric tag links'; RetentionPolicyTagLinks = 123 }
    [pscustomobject]@{ Name = 'String tag links'; RetentionPolicyTagLinks = '' }
}

function Get-PurviewExchangeRetentionTag {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-RetentionPolicyTag'
    [pscustomobject]@{
        Name = 'Retention tag'; Id = ' '; RetentionId = 'tag-id'; Type = 'All'; RetentionAction = 'MoveToArchive'
        AgeLimitForRetention = '365.00:00:00'; RetentionEnabled = $false; Raw = 'fake-secret'
    }
}

function Get-PurviewJournalRule {
    [CmdletBinding()]
    param()
    if ($env:TEST_JOURNAL_JSON) {
        Invoke-FakeRead 'Get-JournalRule'
        return ($env:TEST_JOURNAL_JSON | ConvertFrom-Json)
    }
    $getter = if ($env:TEST_DATA -eq 'transport-config') { 'Get-TransportConfig' } else { 'Get-JournalRule' }
    Invoke-FakeRead $getter
    [pscustomobject]@{
        JournalRules = @(
            [pscustomobject]@{
                Name = 'Journal rule'; RuleId = 'journal-id'; Id = 'lower-priority-id'; JournalEmailAddress = 'journal@example.test'
                Scope = 'Global'; Enabled = $true; Raw = 'fake-secret'
            }
            [pscustomobject]@{
                Name = 'Second rule'; RuleId = ' '; ExchangeObjectId = 'exchange-rule-id'; Identity = 'lower-priority-identity'
                JournalEmailAddress = 123; Scope = 'External'; Enabled = 'False'
            }
        )
        RuleCount = 2; AlternateJournalingMailbox = 'fake-secret'; TransportConfig = @{ Raw = 'fake-secret' }
    }
}

function Get-PurviewManagementRole {
    [CmdletBinding()]
    param([string]$RoleType)
    Invoke-FakeRead 'Get-ManagementRole'
    @(
        [pscustomobject]@{
            Name = 'Review role'; RoleId = 'role-id'; Id = 'lower-priority-id'; RoleType = 'Review'
            Description = ('d' * 499) + [char]::ConvertFromUtf32(0x1F600); RoleEntries = @('fake-secret')
        }
        [pscustomobject]@{
            Name = 'Audit role'; RoleId = ' '; ImmutableIdentity = 'audit-role-id'; RoleType = 'Audit'
        }
        [pscustomobject]@{ RoleId = 'r1'; UnrestrictedName = 'Audit reviewer' }
        [pscustomobject]@{ UnrestrictedName = 'Other reviewer' }
    ) | Where-Object { -not $RoleType -or $_.RoleType -ceq $RoleType }
}

function Get-PurviewComplianceManagerAssessment {
    [CmdletBinding()]
    param([string]$RegulationName, [string]$GroupName, [int]$PageSize = 100)
    Invoke-FakeRead 'Get-PurviewComplianceManagerAssessment'
    if ($env:TEST_DATA -eq 'malformed') { return [psobject]42 }
    if ($env:TEST_DATA -eq 'array-identities') {
        @{ Name = @('array name'); TemplateId = 'template-id' }
        @{ Name = 'Assessment name'; TemplateId = @('array template') }
        @{ Name = @('array name'); TemplateId = @('array template') }
        return
    }
    @(
        @{ Name = 'Different group'; RegulationName = 'Standard'; GroupName = 'Other' }
        @{ Name = 'Different regulation'; RegulationName = 'Other'; GroupName = 'Research' }
        [pscustomobject]@{
            Name = 'Pilot'; RegulationName = 'Standard'; GroupName = 'Research'; GroupId = 'group-id'
            ProductName = 'Microsoft 365'; RegulationId = 'regulation-id'; TemplateId = 'template-id'; Raw = 'fake-secret'
        }
        @{ Name = 'Second assessment'; RegulationName = 'Standard'; GroupName = 'Research'; ProductName = @{ Raw = 'fake-secret' } }
    ) | Select-Object -First $PageSize | Where-Object {
        (-not $PSBoundParameters.ContainsKey('RegulationName') -or $_.RegulationName -ieq $RegulationName) -and
        (-not $PSBoundParameters.ContainsKey('GroupName') -or $_.GroupName -ieq $GroupName)
    }
}

function Get-PurviewComplianceManagerImprovementAction {
    [CmdletBinding()]
    param([string]$ServiceName, [string]$ActionStatus, [int]$PageSize = 500)
    Invoke-FakeRead 'Get-PurviewComplianceManagerImprovementAction'
    if ($env:TEST_DATA -eq 'array-identities') {
        @{ Id = @('array ID'); Title = 'Action title' }
        @{ Id = 'action-id'; Title = @('array title') }
        @{ Id = @('array ID'); Title = @('array title') }
        return
    }
    @(
        @{ Id = 'closed'; ServiceName = 'Exchange'; ActionStatus = 'Closed' }
        @{ Id = 'different-service'; ServiceName = 'Teams'; ActionStatus = 'Open' }
        @{ Id = 'action-1'; Title = 'Pilot'; ServiceName = 'Exchange'; ActionStatus = 'Open'
            Score = 2.5; MaxScore = 10; AssignedTo = 'private-assignee@example.test' }
        @{ Id = 'action-2'; ServiceName = 'Exchange'; ActionStatus = 'Open'; Score = '2'; MaxScore = @{ value = 10 } }
        @{ Id = 'action-3'; ServiceName = 'Exchange'; ActionStatus = 'Open'; Score = $false; MaxScore = @(10) }
        @{ Id = 'action-4'; ServiceName = 'Exchange'; ActionStatus = 'Open'; Score = [double]::NaN; MaxScore = [double]::PositiveInfinity }
    ) | Select-Object -First $PageSize | Where-Object {
        (-not $PSBoundParameters.ContainsKey('ServiceName') -or $_.ServiceName -ieq $ServiceName) -and
        (-not $PSBoundParameters.ContainsKey('ActionStatus') -or $_.ActionStatus -ieq $ActionStatus)
    }
}

function Get-PurviewManagementRoleAssignment {
    [CmdletBinding()]
    param([string]$Role)
    Invoke-FakeRead 'Get-ManagementRoleAssignment'
    if ($env:TEST_DATA -eq 'array-identities') {
        return @{ Role = @('Audit') }
    }
    @(
        @{ Role = 'Review'; RoleAssigneeType = 'RoleGroup' }
        @{ Role = 'Audit'; RoleAssigneeType = 'User'; AssignmentMethod = 'Direct'; Enabled = @{ Value = $true }; IsEnabled = $false
            Name = 'Audit-private-assignee@example.test'; Identity = 'private-assignee@example.test'
            RoleAssignee = 'private-assignee@example.test'; RoleAssigneeName = 'Private Assignee' }
    ) | Where-Object { -not $PSBoundParameters.ContainsKey('Role') -or $_.Role -ieq $Role }
}

function Get-PurviewRoleAssignmentPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-RoleAssignmentPolicy'
    [pscustomobject]@{ Name = @{ Value = 'fake-secret' }; DisplayName = ' '; UnrestrictedName = 'Default policy'
        Guid = @('invalid'); ExchangeObjectId = 'policy-1'; IsDefault = $true; Description = 'd' * 530
        AssignedRoles = @('role-a', $null, 'role-b') }
    [pscustomobject]@{ Name = 'Null roles'; AssignedRoles = $null }
    @{ Name = 'Empty roles'; AssignedRoles = @() }
    @{ Name = 'Missing roles' }
    @{ Name = 'Boolean roles'; AssignedRoles = $false }
    @{ Name = 'Numeric roles'; AssignedRoles = 123 }
    @{ Name = 'String roles'; AssignedRoles = '' }
    @{ Name = 'Object roles'; AssignedRoles = @{ Name = 'role-a' } }
    @{ Id = 'policy-id-only' }
    @{ ImmutableId = 'policy-immutable-id-only' }
}

function Get-PurviewCaseHoldRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead 'Get-CaseHoldRule'
    Get-FakeRule -Policy $Policy
    if (-not $PSBoundParameters.ContainsKey('Policy')) {
        @{ Id = 'rule-id-only' }
        @{ ImmutableId = 'rule-immutable-id-only' }
    }
    if (-not $PSBoundParameters.ContainsKey('Policy') -or $Policy -ieq 'structured-fallback') {
        [pscustomobject]@{
            RuleId = @('fake-secret'); Guid = ' '; ExchangeObjectId = 'case-rule-id'
            Name = @('fake-secret'); DisplayName = ' '; UnrestrictedName = 'Case rule'
            Policy = @{ Value = 'fake-secret' }; PolicyName = ''; PolicyId = $null; PolicyGuid = 'structured-fallback'
            Enabled = @{ Value = $true }; IsEnabled = 'false'; Disabled = @($false); IsDisabled = 'true'
        }
    }
}

function Get-PurviewTransportRule {
    [CmdletBinding()]
    param([string]$State, [string]$Mode)
    Invoke-FakeRead 'Get-TransportRule'
    $boundary = [char]::ConvertFromUtf32(0x1F600) * 32
    @(
        @{ Id = 'transport-id'; State = 'Disabled'; Mode = 'Enforce' }
        @{ ImmutableId = 'transport-immutable-id'; State = 'Enabled'; Mode = 'Audit'; Priority = @('2') }
        @{ RuleId = 'transport-rule'; Name = @('fake-secret'); DisplayName = 'Mail flow rule'
            State = 'Enabled'; Mode = 'Enforce'; Priority = 2; Description = @('fake-secret'); Comments = 'd' * 530 }
        @{ RuleId = @('fake-secret'); Name = @('fake-secret'); State = $boundary; Mode = $boundary
            Id = 'boundary'; Description = @('fake-secret') }
        @{ Id = 'minimum'; State = 'x'; Mode = 'x' }
    ) | Where-Object {
        (-not $PSBoundParameters.ContainsKey('State') -or $_.State -ieq $State) -and
        (-not $PSBoundParameters.ContainsKey('Mode') -or $_.Mode -ieq $Mode)
    }
}

function Get-PurviewAcceptedDomain {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-AcceptedDomain'
    @{ Guid = @('fake-secret'); Id = 'accepted-id'; Name = 'Accepted domain'; DomainName = 'example.test'
        DomainType = 'Authoritative'; Default = 'true' }
    @{ ImmutableId = 'accepted-immutable-id'; Name = @('fake-secret'); DomainName = @('fake-secret')
        DomainType = @('fake-secret'); Default = @($false) }
}

function Get-PurviewRemoteDomain {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-RemoteDomain'
    @{ Id = 'remote-id'; Name = 'Remote domain'; DomainName = 'remote.example.test'
        AutoForwardEnabled = $false; AutoReplyEnabled = $true }
    @{ ImmutableId = 'remote-immutable-id'; Name = @('fake-secret'); DomainName = @('fake-secret')
        AutoForwardEnabled = @($true); AutoReplyEnabled = @($true) }
}

function Get-PurviewDeviceTenantPolicy {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-DeviceTenantPolicy'
    if ($env:TEST_DATA -eq 'empty') { return }
    @{ PolicyId = @('fake-secret'); Id = 'device-id'; DisplayName = 'Device policy'
        Enabled = @($true); IsEnabled = 'false'; Mode = 'Enable'; Comment = @('fake-secret'); Description = 'Managed devices' }
    @{ PolicyGuid = @('fake-secret'); ImmutableId = 'device-immutable-id'; Name = @('fake-secret')
        Mode = @('fake-secret'); Comment = @('fake-secret') }
}

function Get-PurviewOrganizationConfig {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-OrganizationConfig'
    if ($env:TEST_ORGANIZATION_CONFIG_JSON) {
        return ($env:TEST_ORGANIZATION_CONFIG_JSON | ConvertFrom-Json -Depth 50)
    }
    [pscustomobject]@{
        Name = 'Example'; DisplayName = 'Example Organization'; AuditDisabled = $false
        OAuth2ClientProfileEnabled = $true; MailTipsAllTipsEnabled = 'true'; DefaultPublicFolderAgeLimit = '30.00:00:00'
        OrganizationId = @{ InternalList = @('fake-secret') }
    }
}

function Get-PurviewComplianceManagerRegulationTemplate {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    @{ Id = 'template-1'; Title = 'Regulation template'; Category = 'Privacy'; Certification = 'Example'
        IsPremium = $false; Raw = 'fake-secret' }
    @{ Id = @('fake-secret'); ImmutableId = 'template-2'; Name = @('fake-secret'); Title = 'Second template'
        Category = @('fake-secret'); Certification = @('fake-secret'); IsPremium = @($true) }
}

function Get-PurviewDlpEdmSchema {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    if ($env:TEST_DATA -eq 'empty') { return }
    @{ Id = 'schema-1'; Name = 'Example schema'; Description = 'd' * 530; DataStoreName = 'directory'
        Created = '2026-12-01T12:00:00Z'; Modified = '2026-12-02T12:00:00Z'; SchemaXml = 'fake-secret' }
    @{ Id = @('fake-secret'); ImmutableId = 'schema-2'; Name = @('fake-secret'); Description = @('fake-secret')
        DataStoreName = @('fake-secret'); Created = @('2026-12-01'); LastModifiedDateTime = '2026-12-03T12:00:00Z' }
}

function Get-PurviewEDiscoveryRoleMapping {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    if ($env:TEST_ROLE_MAPPING_JSON) {
        ConvertFrom-Json -InputObject $env:TEST_ROLE_MAPPING_JSON -AsHashtable
        return
    }
    @{ DisplayName = 'Case Management'; RoleType = 'RBACRole'; RoleName = 'CaseManagement'; RoleId = 'role-1'
        RoleGroupCount = 1; RoleGroupNames = @('fake-secret'); RoleGroups = @(@{ Members = @('fake-secret') }) }
    @{ RoleId = @('fake-secret'); Id = 'role-2'; DisplayName = @('fake-secret'); RoleName = @('fake-secret')
        RoleType = @('fake-secret'); RoleGroupCount = @(1); RoleGroups = 'fake-secret' }
}

if ($env:TEST_STATUS_RECORD_JSON) {
    function Get-PurviewInsiderRiskTenantStatus {
        [CmdletBinding()]
        param()
        Invoke-FakeRead
        return (ConvertFrom-Json -InputObject $env:TEST_STATUS_RECORD_JSON -NoEnumerate -AsHashtable)
    }
    function Get-PurviewCommunicationComplianceServiceSetting {
        [CmdletBinding()]
        param()
        Invoke-FakeRead
        return (ConvertFrom-Json -InputObject $env:TEST_STATUS_RECORD_JSON -NoEnumerate -AsHashtable)
    }
}

if ($env:TEST_ROUTE_RESPONSE_JSON) {
    function Resolve-PurviewInsiderRiskTenantId ($RequestedTenantId) {
        return $RequestedTenantId ?? $env:PURVIEW_MCP_TENANT_ID
    }

    function Get-PurviewPageHeader ($Page, $TenantId) { return @{} }
    function Get-PurviewPortalRequestHeader ($TenantId, $RefererPath, $ClientPage) { return @{} }

    function Invoke-PurviewRegisteredRoute ($Name, $Headers, $TenantId) {
        if ($Name -notin 'GetPurviewInsiderRiskTenantStatus', 'GetCommunicationComplianceServiceSetting', 'GetEDiscoveryRoleMapping') {
            throw 'Unexpected fixture route'
        }
        Invoke-FakeRead
        # Use the normal pipeline behavior of the proxy for these three routes.
        ConvertFrom-Json -InputObject $env:TEST_ROUTE_RESPONSE_JSON
    }

    . (Join-Path $PSScriptRoot 'Get-PurviewInsiderRiskTenantStatus.ps1')
    . (Join-Path $PSScriptRoot 'Get-PurviewCommunicationComplianceServiceSetting.ps1')
    . (Join-Path $PSScriptRoot 'Get-PurviewEDiscoveryRoleMapping.ps1')
}

function Get-PurviewInsiderRiskPolicyScoringDefault {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    [pscustomobject]@{
        Scenario = 'DepartingEmployeeSPV'; TriggerGroupingCategoryCount = 2; IndicatorGroupingCategoryCount = 4
        ExtensibleIndicatorGroupingCategoryCount = 1; ExtensibleTriggerGroupingCategoryCount = 0
        Raw = @{
            Scenario = 'DepartingEmployeeSPV'; Details = 'fake-secret'
            TriggerGroupingCategories = @(1, 2); IndicatorGroupingCategories = @(1, 2, 3, 4)
            ExtensibleIndicatorGroupingCategories = @(1); ExtensibleTriggerGroupingCategories = @()
        }
    }
}

function Get-PurviewInsiderRiskOnboardingChecklist {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    if ($env:TEST_OBJECT_JSON) { return (ConvertFrom-Json $env:TEST_OBJECT_JSON) }
    [pscustomobject]@{
        Id = 'checklist'; Version = 2; AssignRolesToTeamStatus = 'Complete'; ReviewUsersStatus = 'Pending'
        Completed = $false; Users = @('fake-secret')
    }
}

function Get-PurviewDataSecurityOverview {
    [CmdletBinding()]
    param()
    Invoke-FakeRead
    if ($env:TEST_OBJECT_JSON) { return (ConvertFrom-Json $env:TEST_OBJECT_JSON) }
    [pscustomobject]@{
        TotalNotProtectedItemCount = 42.0
        Raw = @{
            OverallProtectionStatus = @{ Clouds = @(@{ NotProtectedItemCount = 40 }, @{ NotProtectedItemCount = 2 }) }
            ScanStatus = @{ Records = @() }
            SensitiveInformationTypeByWorkload = @{ Records = @(@{ Name = 'fake-secret'; Count = 3 }) }
        }
    }
}

if ($env:TEST_OVERVIEWS_JSON -or $env:TEST_RAW_HTTP_JSON) {
    function Resolve-PurviewSessionTenantId { $env:PURVIEW_MCP_TENANT_ID }
}

if ($env:TEST_OVERVIEWS_JSON -or $env:TEST_SCORING_JSON) {
    . (Join-Path $PSScriptRoot 'Get-PurviewDataSecurityOverview.ps1')
    . (Join-Path $PSScriptRoot 'Get-PurviewInsiderRiskPolicyScoringDefault.ps1')
    function Resolve-PurviewInsiderRiskTenantId ($RequestedTenantId) { return $env:PURVIEW_MCP_TENANT_ID }
    function Get-PurviewPageHeader ($Page, $TenantId, $Accept, [switch]$IncludeAcceptedStatusCode) { return @{} }
    $script:overviewIndex = -1
    if ($env:TEST_OVERVIEWS_JSON) {
        $script:overviews = ConvertFrom-Json $env:TEST_OVERVIEWS_JSON -NoEnumerate
    }

    function Invoke-PurviewRegisteredRoute ($Name, $Headers, $TenantId) {
        Invoke-FakeRead
        switch ($Name) {
            'GetPurviewInsiderRiskPolicyScoringDefault' { return (ConvertFrom-Json $env:TEST_SCORING_JSON) }
            'GetOverallProtectionStatus' {
                $script:overviewIndex++
                return ,$script:overviews[$script:overviewIndex].protection
            }
            'GetHomeScanStatusAggregate' { return ,$script:overviews[$script:overviewIndex].scan }
            'GetHomeSensitiveInformationTypeWorkloadAggregate' { return ,$script:overviews[$script:overviewIndex].workload }
            default { throw 'Unexpected fixture route' }
        }
    }
}

function Get-PurviewInboundConnector {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-InboundConnector'
    [pscustomobject]@{
        Guid = @('fake-secret'); ExchangeObjectId = 'in'; Name = 'Inbound'; ConnectorType = 'Partner'
        Enabled = $false; RequireTls = $true; Comment = ('x' * 499) + [char]::ConvertFromUtf32(0x1F600)
    }
}

function Get-PurviewOutboundConnector {
    [CmdletBinding()]
    param()
    Invoke-FakeRead 'Get-OutboundConnector'
    [pscustomobject]@{
        ImmutableId = 'out'; Name = @('fake-secret'); UnrestrictedName = 'Outbound'; ConnectorType = @('fake-secret')
        Enabled = @($true); TlsSettings = 'DomainValidation'; UseMXRecord = $false; Comment = @('fake-secret')
    }
}

if ($env:TEST_RAW_HTTP_JSON) {
    # Let the sibling transports parse literal JSON, including duplicate keys. Only
    # the HTTP boundary is synthetic. Each override applies to one request.
    . (Join-Path $PSScriptRoot 'Invoke-PurviewAdminApiCommand.ps1')
    . (Join-Path $PSScriptRoot 'Invoke-PurviewPortalRequest.ps1')
    . (Join-Path $PSScriptRoot 'Invoke-PurviewProxyRequest.ps1')
    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
    $script:rawResponses = ConvertFrom-Json $env:TEST_RAW_HTTP_JSON -AsHashtable -DateKind String
    function Get-PurviewPortalContextHeaders { @{ 'x-xsrf-token' = 'fake-secret' } }
    function Get-PurviewSessionDefault { @{ Shared = $true } }
    function Copy-PurviewSessionForSingleAttempt { [Microsoft.PowerShell.Commands.WebRequestSession]::new() }
    function Invoke-PurviewSessionWebRequest {
        param($Request, $ExcludeDefaultHeaders)
        $route = ([uri]$Request.Uri).Segments[-1]
        if ($route -ceq 'AuditLogSearch') { $route = 'GetAuditLogSearch' }
        if ($route -eq 'InvokeCommand') { $route = (ConvertFrom-Json $Request.Body).CmdletInput.CmdletName }
        if ($env:TEST_HTTP_MARKER) { Add-Content -LiteralPath $env:TEST_HTTP_MARKER -Value $route }
        $status = if ($script:rawResponses.Contains($route) -and $env:TEST_HTTP_STATUS -and
            (-not $env:TEST_HTTP_ROUTE -or $env:TEST_HTTP_ROUTE -ceq $route)) { [int]$env:TEST_HTTP_STATUS } else { 200 }
        $content = $script:rawResponses[$route] ?? $script:responses[$route]
        if ($content -is [array]) {
            # Consecutive Graph pages share the same route.
            $script:rawResponses[$route] = @($content | Select-Object -Skip 1)
            $content = $content[0]
        } else {
            $script:rawResponses.Remove($route)
        }
        if ($null -eq $content) { throw 'Unexpected fixture route' }
        [pscustomobject]@{ StatusCode = $status; Content = $content; Headers = @{ 'Content-Type' = 'application/json' } }
    }
}

Export-ModuleMember -Function '*-Purview*'
