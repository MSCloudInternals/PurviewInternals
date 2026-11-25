param(
    [string]$ModulePath = (Join-Path $PSScriptRoot '..\..\PurviewInternals\PurviewInternals.psd1')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$reads = @{
    list_sensitivity_labels = @('GetSensitivityLabel', '/di/find/Label?filter=SkipValidation%20eq%20%27true%27')
    list_sensitivity_label_policies = @('GetSensitivityLabelPolicy', '/di/find/LabelPolicy?filter=SkipBindings%20eq%20true%20AND%20SkipScopes%20eq%20true')
    list_retention_labels = @('GetRetentionLabel', '/di/find/ComplianceTag')
    list_retention_policies = @('GetRetentionPolicy', '/di/find/RetentionCompliancePolicy?filter=RetentionRuleTypes%20eq%20True')
    list_retention_label_policies = @('GetRetentionLabelPolicy', '/di/find/RetentionCompliancePolicy')
    list_dlp_policies = @('GetDlpCompliancePolicySummary', '/di/find/DlpCompliancePolicy?filter=Summary%20eq%20true')
    list_dlp_rules = @('GetDlpComplianceRule', '/di/find/DlpComplianceRule?filter=Lite%20eq%20true')
    list_sensitive_information_types = @('GetDlpSensitiveInformationType', '/di/find/DlpSensitiveInformationType')
    list_insider_risk_policies = @('GetInsiderRiskPolicy', '/di/find/InsiderRiskPolicy?PageSize=200&filter=SkipPolicyHealth%20eq%20true')
    list_information_barrier_policies = @('GetPurviewInformationBarrierPolicy', '/di/find/InformationBarrierPolicy?tenantId={EncodedTenantId}')
    list_information_barrier_segments = @('GetPurviewInformationBarrierSegment', '/di/find/OrganizationSegment?tenantId={EncodedTenantId}')
    list_trainable_classifiers = @('GetTrainableClassifierMetadata', '/gws/ipmlservice/CategoryTrainingModel/ModelMetadata?type=GlobalOOB%2CCustomizedOOB%2CCategoryModel')
    list_communication_compliance_policies = @('GetCommunicationCompliancePolicy', '/gws/CommsComplianceService/api/v1/Supervision/Policy?$top=25')
    list_ediscovery_cases = @('GetEDiscoveryCase', '/aedmcc/ediscovery/v1/purviewcases')
    get_audit_status = @('GetAuditEnabled', '/adtsch/AuditEnabled')
}

function Send-Response {
    param([string]$Id, [bool]$Ok, $Data, [string]$Code)

    $response = @{ id = $Id; ok = $Ok }
    if ($Ok) { $response.data = $Data } else { $response.error = $Code }
    $json = ConvertTo-Json -InputObject $response -Depth 8 -Compress
    if ([Text.Encoding]::UTF8.GetByteCount($json) -gt 256 * 1024) {
        $json = ConvertTo-Json -InputObject @{ id = $Id; ok = $false; error = 'invalid_response' } -Compress
    }
    [Console]::Out.WriteLine($json)
    [Console]::Out.Flush()
}

function Get-Field {
    param([hashtable]$Record, [string[]]$Names)

    foreach ($name in $Names) {
        if ($Record.ContainsKey($name) -and $null -ne $Record[$name]) { return $Record[$name] }
    }
    return $null
}

function ConvertTo-SummaryText {
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime] -or $Value -is [datetimeoffset]) {
        return $Value.ToString('o', [cultureinfo]::InvariantCulture)
    }
    if ($Value -isnot [string] -and $Value -isnot [long] -and $Value -isnot [int]) { throw 'invalid_response' }
    $text = [string]$Value
    if ($text.Length -gt 500) {
        $script:fieldsTruncated = $true
        return $text.Substring(0, 500)
    }
    return $text
}

function ConvertTo-Summary {
    param($Record)

    if ($Record -isnot [hashtable]) { throw 'invalid_response' }
    $id = ConvertTo-SummaryText (Get-Field $Record @('Id', 'ImmutableIdentity', 'Guid', 'Identity', 'PolicyId', 'CaseId'))
    $name = ConvertTo-SummaryText (Get-Field $Record @('DisplayName', 'Name', 'CaseName'))
    if ([string]::IsNullOrWhiteSpace($id) -and [string]::IsNullOrWhiteSpace($name)) { throw 'invalid_response' }
    $enabled = Get-Field $Record @('Enabled', 'IsEnabled')
    if ($null -ne $enabled -and $enabled -isnot [bool]) {
        $parsed = $false
        if ($enabled -isnot [string] -or -not [bool]::TryParse($enabled, [ref]$parsed)) { throw 'invalid_response' }
        $enabled = $parsed
    }
    $status = Get-Field $Record @('State', 'Status')
    if ($status -is [hashtable]) { $status = Get-Field $status @('State') }
    return @{
        id = $id
        name = $name
        description = ConvertTo-SummaryText (Get-Field $Record @('Description', 'Comment'))
        status = ConvertTo-SummaryText $status
        mode = ConvertTo-SummaryText (Get-Field $Record @('Mode', 'ApplicationMode'))
        enabled = $enabled
        created = ConvertTo-SummaryText (Get-Field $Record @('CreatedDateTime', 'CreationTimeUtc', 'CreationTime', 'CreatedTime'))
        modified = ConvertTo-SummaryText (Get-Field $Record @('LastModifiedDateTime', 'ModificationTimeUtc', 'ModificationTime', 'LastModifiedTime'))
    }
}

function ConvertTo-Page {
    param($Payload, [int]$Page, [int]$PageSize)

    $upstreamTruncated = $false
    $records = $Payload
    if ($Payload -is [hashtable]) {
        if ($Payload.ContainsKey('error') -or $Payload.ContainsKey('Error') -or
            ($Payload.ContainsKey('ResultCode') -and $Payload.ResultCode -notin @('Success', 'NoContent'))) {
            throw 'upstream_failed'
        }
        foreach ($key in @('@odata.nextLink', 'nextLink', 'ContinuationToken', 'NextPageToken')) {
            if ($Payload.ContainsKey($key) -and -not [string]::IsNullOrWhiteSpace([string]$Payload[$key])) {
                $upstreamTruncated = $true
            }
        }
        if ($Payload.ContainsKey('ResultData')) {
            if ($null -eq $Payload.ResultData) {
                if ($Payload.ResultCode -ne 'NoContent') { throw 'invalid_response' }
                $records = @()
            } else { $records = $Payload.ResultData }
        } elseif ($Payload.ContainsKey('value')) {
            $records = $Payload.value
        } else { throw 'invalid_response' }
    }
    if ($records -isnot [array]) { throw 'invalid_response' }
    $script:fieldsTruncated = $false
    $offset = ($Page - 1) * $PageSize
    $items = @(for ($index = $offset; $index -lt [Math]::Min($records.Count, $offset + $PageSize); $index++) {
        ConvertTo-Summary $records[$index]
    })
    return @{
        items = $items
        page = $Page
        pageSize = $PageSize
        hasMore = ($records.Count -gt ($offset + $PageSize))
        upstreamTruncated = $upstreamTruncated
        fieldsTruncated = $script:fieldsTruncated
    }
}

$module = $null
$connected = $false
while ($null -ne ($line = [Console]::In.ReadLine())) {
    $id = ''
    try {
        if ([Text.Encoding]::UTF8.GetByteCount($line) -gt 16 * 1024) { throw 'invalid_request' }
        try { $request = ConvertFrom-Json -InputObject $line -AsHashtable -Depth 8 -ErrorAction Stop }
        catch { throw 'invalid_request' }
        if ($request -isnot [hashtable] -or $request.Count -ne 3 -or
            $request.id -isnot [string] -or $request.id -cnotmatch '^[0-9]{1,16}$' -or
            $request.operation -isnot [string] -or $request.args -isnot [hashtable]) { throw 'invalid_request' }
        $id = $request.id
        $operation = $request.operation
        if ($operation -cnotin @($reads.Keys)) { throw 'operation_not_allowed' }
        $arguments = $request.args
        if ($operation -ceq 'get_audit_status') {
            if ($arguments.Count -ne 0) { throw 'invalid_arguments' }
        } else {
            if ($arguments.Count -ne 2 -or -not $arguments.ContainsKey('page') -or -not $arguments.ContainsKey('pageSize')) { throw 'invalid_arguments' }
            foreach ($key in @('page', 'pageSize')) {
                if ($arguments[$key] -isnot [long] -and $arguments[$key] -isnot [int]) { throw 'invalid_arguments' }
            }
            if ($arguments.page -lt 1 -or $arguments.page -gt 10 -or $arguments.pageSize -lt 1 -or $arguments.pageSize -gt 50) { throw 'invalid_arguments' }
        }

        if (-not $connected -and [string]::IsNullOrWhiteSpace($env:PURVIEW_MCP_SCCAUTH)) { throw 'not_connected' }
        if ($env:PURVIEW_MCP_TENANT_ID -cnotmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { throw 'invalid_configuration' }
        if (-not $module) {
            try { $module = Import-Module $ModulePath -Force -PassThru -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null }
            catch { throw 'invalid_configuration' }
        }
        if (-not $connected) {
            try {
                # Validation normally acquires tokens; MCP only initializes the cookie session.
                & $module {
                    Connect-PurviewPortal -SccAuth $env:PURVIEW_MCP_SCCAUTH -TenantId $env:PURVIEW_MCP_TENANT_ID -SkipValidation | Out-Null
                } 3>$null 4>$null 5>$null 6>$null
            } catch { throw 'not_connected' }
            $connected = $true
            $env:PURVIEW_MCP_SCCAUTH = $null
        }

        $read = $reads[$operation]
        $response = & $module {
            param($Read, $Operation)
            $route = Get-PurviewRegisteredRoute -Name $Read[0]
            if ($route.stable -ne $true -or $route.method -cne 'GET' -or $route.surface -cne 'Proxy' -or
                $route.path -cne $Read[1] -or $route.PSObject.Properties.Name -contains 'body') { throw 'operation_not_allowed' }
            $headers = switch -CaseSensitive ($Operation) {
                'get_audit_status' { Get-PurviewAuditPageHeader -TenantId $env:PURVIEW_MCP_TENANT_ID }
                'list_information_barrier_policies' { Get-PurviewInformationBarrierPageHeader -TenantId $env:PURVIEW_MCP_TENANT_ID -RefererPath '/informationbarrier/policies' }
                'list_information_barrier_segments' { Get-PurviewInformationBarrierPageHeader -TenantId $env:PURVIEW_MCP_TENANT_ID -RefererPath '/informationbarrier/segments' }
                'list_trainable_classifiers' { Get-PurviewPortalRequestHeader -TenantId $env:PURVIEW_MCP_TENANT_ID -RefererPath '/datalifecyclemanagement/dataclassification/trainableclassifiers' -ClientPage 'dataclassificationtrainableclassifiers@mip' }
                'list_communication_compliance_policies' { Get-PurviewPortalRequestHeader -TenantId $env:PURVIEW_MCP_TENANT_ID -RefererPath '/settings/application-settings/communicationcompliance' -ClientPage '/settings/application-settings/communicationcompliance' }
                'list_ediscovery_cases' { Get-PurviewPortalRequestHeader -TenantId $env:PURVIEW_MCP_TENANT_ID -RefererPath '/settings/application-settings/ediscovery' -ClientPage '/settings/application-settings/ediscovery' }
                default { @{} }
            }
            Invoke-PurviewRegisteredRoute -Name $Read[0] -TenantId $env:PURVIEW_MCP_TENANT_ID -Headers $headers -RawResponse
        } $read $operation 3>$null 4>$null 5>$null 6>$null
        if ($response.StatusCode -in @(401, 403)) { throw 'not_connected' }
        if ($response.StatusCode -ne 200) { throw 'upstream_failed' }
        if ($response.Content -isnot [string] -or [Text.Encoding]::UTF8.GetByteCount($response.Content) -gt 2 * 1024 * 1024) { throw 'invalid_response' }
        try { $payload = ConvertFrom-Json -InputObject $response.Content -AsHashtable -NoEnumerate -Depth 50 -ErrorAction Stop }
        catch { throw 'invalid_response' }
        if ($operation -ceq 'get_audit_status') {
            if ($payload -isnot [bool]) { throw 'invalid_response' }
            $data = @{ enabled = $payload }
        } else {
            $data = ConvertTo-Page $payload $arguments.page $arguments.pageSize
        }
        Send-Response -Id $id -Ok $true -Data $data
    } catch {
        $code = if ($_.Exception.Message -in @('invalid_request', 'invalid_arguments', 'operation_not_allowed', 'not_connected', 'invalid_configuration', 'invalid_response', 'upstream_failed')) {
            $_.Exception.Message
        } elseif ($_.Exception.Message -match '\b(401|403)\b') { 'not_connected' } else { 'upstream_failed' }
        Send-Response -Id $id -Ok $false -Code $code
    }
}
