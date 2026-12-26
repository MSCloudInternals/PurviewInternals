$WarningPreference = 'SilentlyContinue'
$InformationPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

. (Join-Path $PSScriptRoot 'Connection.ps1')
. (Join-Path $PSScriptRoot 'Operations.ps1')

function Test-BoundedInteger {
    param($Value, [int]$Maximum)
    return ($Value -is [int] -or $Value -is [long]) -and $Value -ge 1 -and $Value -le $Maximum
}

function Assert-ArgumentSet {
    param([string]$Operation, [hashtable]$Arguments)

    # Status and settings reads accept only an empty argument object.
    if ($Operation.StartsWith('get_', [StringComparison]::Ordinal)) {
        if ($Arguments.psbase.Count -ne 0) { throw 'invalid_arguments' }
        return
    }
    $supportsOffset = $Operation -cin $metadataLists -or $Operation -cin @(
        'list_device_configuration_policies', 'list_communication_compliance_settings', 'list_dlp_sit_rule_packages')
    if ($supportsOffset -and $Arguments.ContainsKey('limit')) {
        $offset = $Arguments.offset ?? 0
        if (-not (Test-BoundedInteger $Arguments.limit 50) -or
            ($Arguments.ContainsKey('offset') -and $null -eq $Arguments.offset) -or
            ($offset -isnot [int] -and $offset -isnot [long]) -or
            $offset -lt 0 -or $offset -gt (500 - $Arguments.limit) -or
            $Arguments.ContainsKey('page') -or $Arguments.ContainsKey('pageSize')) { throw 'invalid_arguments' }
        $allowed = @('limit', 'offset')
    } else {
        $allowed = @('pageSize')
        if (-not (Test-BoundedInteger $Arguments.pageSize 50)) { throw 'invalid_arguments' }
        if ($Operation -ceq 'search_activity_explorer') {
            $allowed += 'days'
            if (-not (Test-BoundedInteger $Arguments.days 30)) { throw 'invalid_arguments' }
        } else {
            $allowed += 'page'
            if (-not (Test-BoundedInteger $Arguments.page 10)) { throw 'invalid_arguments' }
        }
    }
    switch -CaseSensitive ($Operation) {
        { $_ -cin $ruleOperations } {
            $allowed += 'policy'
            if ($Arguments.ContainsKey('policy') -and
                ($Arguments.policy -isnot [string] -or $Arguments.policy.Length -notin 1..160)) { throw 'invalid_arguments' }
        }
        'list_device_configuration_policies' {
            $allowed += @('identity', 'name')
            foreach ($key in @('identity', 'name')) {
                if ($Arguments.ContainsKey($key) -and
                    ($Arguments[$key] -isnot [string] -or $Arguments[$key].Length -notin 1..160)) { throw 'invalid_arguments' }
            }
        }
        'list_transport_rules' {
            $allowed += @('state', 'mode')
            foreach ($key in @('state', 'mode')) {
                if ($Arguments.ContainsKey($key) -and
                    ($Arguments[$key] -isnot [string] -or $Arguments[$key].Length -notin 1..64)) { throw 'invalid_arguments' }
            }
        }
        'list_compliance_manager_assessments' {
            $allowed += @('regulationName', 'groupName')
            foreach ($key in @('regulationName', 'groupName')) {
                if ($Arguments.ContainsKey($key) -and
                    ($Arguments[$key] -isnot [string] -or $Arguments[$key].Length -notin 1..160)) { throw 'invalid_arguments' }
            }
        }
        'list_compliance_manager_improvement_actions' {
            $allowed += @('serviceName', 'actionStatus')
            if ($Arguments.ContainsKey('serviceName') -and
                ($Arguments.serviceName -isnot [string] -or $Arguments.serviceName.Length -notin 1..160)) { throw 'invalid_arguments' }
            if ($Arguments.ContainsKey('actionStatus') -and
                ($Arguments.actionStatus -isnot [string] -or $Arguments.actionStatus.Length -notin 1..64)) { throw 'invalid_arguments' }
        }
        'list_management_role_assignments' {
            $allowed += 'role'
            if ($Arguments.ContainsKey('role') -and
                ($Arguments.role -isnot [string] -or $Arguments.role.Length -notin 1..160)) { throw 'invalid_arguments' }
        }
        'list_management_roles' {
            $allowed += 'roleType'
            if ($Arguments.ContainsKey('roleType') -and
                ($Arguments.roleType -isnot [string] -or $Arguments.roleType.Length -notin 1..160)) { throw 'invalid_arguments' }
        }
        'list_compliance_searches' {
            $allowed += 'case'
            if ($Arguments.ContainsKey('case') -and
                ($Arguments.case -isnot [string] -or $Arguments.case.Length -notin 1..160)) { throw 'invalid_arguments' }
        }
        'list_compliance_search_actions' {
            $allowed += @('searchName', 'action')
            if ($Arguments.ContainsKey('searchName') -and
                ($Arguments.searchName -isnot [string] -or $Arguments.searchName.Length -notin 1..160)) { throw 'invalid_arguments' }
            if ($Arguments.ContainsKey('action') -and
                ($Arguments.action -isnot [string] -or $Arguments.action -cnotin @('Preview', 'Export', 'Purge'))) {
                throw 'invalid_arguments'
            }
        }
        'list_compliance_cases' {
            $allowed += 'status'
            if ($Arguments.ContainsKey('status') -and
                ($Arguments.status -isnot [string] -or $Arguments.status.Length -notin 1..64)) { throw 'invalid_arguments' }
        }
        'list_sensitive_information_types' {
            $allowed += 'nameContains'
            if ($Arguments.ContainsKey('nameContains') -and
                ($Arguments.nameContains -isnot [string] -or $Arguments.nameContains.Length -notin 1..100)) { throw 'invalid_arguments' }
        }
        'list_entra_roles' {
            $allowed += 'assignedOnly'
            if ($Arguments.ContainsKey('assignedOnly') -and $Arguments.assignedOnly -isnot [bool]) { throw 'invalid_arguments' }
        }
        'list_alert_policies' {
            $allowed += @('severity', 'enabledOnly')
            if ($Arguments.ContainsKey('severity') -and
                ($Arguments.severity -isnot [string] -or $Arguments.severity -cnotin @('Informational', 'Low', 'Medium', 'High'))) {
                throw 'invalid_arguments'
            }
            if ($Arguments.ContainsKey('enabledOnly') -and $Arguments.enabledOnly -isnot [bool]) { throw 'invalid_arguments' }
        }
    }
    foreach ($key in $Arguments.psbase.Keys) {
        if ($key -cnotin $allowed) { throw 'invalid_arguments' }
    }
}

function Send-Response {
    param([string]$Id, [bool]$Ok, $Data, [string]$ErrorCode)

    $response = @{ id = $Id; ok = $Ok }
    if ($Ok) { $response.data = $Data } else { $response.error = $ErrorCode }
    $json = ConvertTo-Json -InputObject $response -Depth 5 -Compress
    # Budget both MCP representations. Including the bridge envelope in both
    # copies is conservative. Reserve space for items, limitReached, RPC and LF.
    # Node still checks the final frame including the client-supplied request ID.
    $bytes = [Text.Encoding]::UTF8.GetByteCount($json)
    if ($Ok -and $bytes -lt 256 * 1024) {
        $escaped = ConvertTo-Json -InputObject $json -Compress
        $bytes += [Text.Encoding]::UTF8.GetByteCount($escaped) + 512
    }
    if ($bytes -ge 256 * 1024) {
        $json = ConvertTo-Json -InputObject @{ id = $Id; ok = $false; error = 'invalid_response' } -Compress
    }
    [Console]::Out.WriteLine($json)
    [Console]::Out.Flush()
}

$module = $null
$connected = $false
$signInAttempted = $false
$configurationInvalid = $false
$jsonOptions = [System.Text.Json.JsonDocumentOptions]::new()
$jsonOptions.AllowDuplicateProperties = $false
$jsonOptions.MaxDepth = 8

while ($null -ne ($line = [Console]::In.ReadLine())) {
    $id = ''
    try {
        if ($line.Length -gt 8192) { throw 'invalid_request' }
        try {
            $document = [System.Text.Json.JsonDocument]::Parse($line, $jsonOptions)
            $document.Dispose()
            $request = ConvertFrom-Json -InputObject $line -NoEnumerate -AsHashtable -DateKind String -Depth 8
        } catch { throw 'invalid_request' }
        if ($request -isnot [hashtable] -or $request.psbase.Count -ne 3 -or
            @($request.psbase.Keys | Where-Object { $_ -cnotin @('id', 'operation', 'args') }).Count -ne 0 -or
            $request.id -isnot [string] -or $request.id -cnotmatch '^[1-9][0-9]{0,15}\z' -or
            $request.operation -isnot [string] -or $request.args -isnot [hashtable]) { throw 'invalid_request' }

        $id = $request.id
        if (-not $operations.ContainsKey($request.operation)) { throw 'operation_not_allowed' }
        Assert-ArgumentSet -Operation $request.operation -Arguments $request.args
        if ($configurationInvalid) { throw 'invalid_configuration' }
        $initial = -not $signInAttempted
        if ($initial) {
            $signInAttempted = $true
            if ([string]::IsNullOrEmpty($env:PURVIEW_MCP_AUTH)) { throw 'not_connected' }
            if ($env:PURVIEW_MCP_AUTH -cnotin @('browser', 'software-passkey')) { throw 'invalid_configuration' }
            try {
                $module = Import-Module (Join-Path $PSScriptRoot '../../PurviewInternals/PurviewInternals.psd1') -PassThru -ErrorAction Stop
                Connect-Operator
                $connected = $true
            } catch {
                if ($_.Exception.Message -ceq 'invalid_configuration') { throw }
                if ((Get-UpstreamErrorCode $_) -ceq 'access_denied') { throw 'access_denied' }
                throw 'not_connected'
            }
        }
        if (-not $connected) { throw 'not_connected' }
        Assert-Operator -Initial:$initial
        $data = Invoke-PortalRead -Operation $request.operation -Parameters $request.args
        Send-Response -Id $id -Ok $true -Data $data
    } catch {
        $code = if ($_.Exception.Message -cin @('invalid_request', 'invalid_arguments', 'operation_not_allowed',
                'invalid_configuration', 'not_connected', 'access_denied', 'not_found', 'invalid_response', 'upstream_failed')) {
            $_.Exception.Message
        } else { 'operation_failed' }
        if ($code -ceq 'invalid_configuration') { $configurationInvalid = $true }
        if ($code -cin @('not_connected', 'access_denied')) {
            $connected = $false
            if ($null -ne $module) {
                try { Disconnect-PurviewPortal -ErrorAction Stop *> $null } catch { $null = $_ }
                $module = $null
            }
        }
        Send-Response -Id $id -Ok $false -ErrorCode $code
    }
}
