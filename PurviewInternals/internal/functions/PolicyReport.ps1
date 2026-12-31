function Test-PurviewPolicyReportDate {
    param($Value)

    if ($Value -is [datetime] -or $Value -is [datetimeoffset]) { return $true }
    if ($Value -isnot [string]) { return $false }
    if ($Value.Length -eq 0) { return $true }

    # Restrict the syntax before parsing calendar dates and offsets. Never reformat the input.
    if ($Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}(?:T[0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:[0-9]{2})?)?\z') {
        return $false
    }
    $parsed = [datetimeoffset]::MinValue
    return [datetimeoffset]::TryParse($Value, [cultureinfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)
}

function Get-PurviewPolicyReport {
    param(
        $Response,
        [string]$ResourceName,
        [Parameter(Mandatory)]
        [ValidateSet('DlpStatus', 'DlpDiagnostics', 'AutoLabelStatus')]
        [string]$View,
        [string]$Identity,
        [string]$DetailGuid
    )

    $detail = $PSBoundParameters.ContainsKey('DetailGuid')
    $dlpStatus = $View -eq 'DlpStatus'
    $states = @('Mode', 'DistributionStatus', 'DistributionSyncStatus')
    $flags = @()
    $dates = @()
    $opaqueRowFields = @()
    $availability = @()
    if ($View -in 'DlpStatus', 'DlpDiagnostics') {
        $opaqueRowFields = 'DistributionResults', 'ErrorMetadata'
        $states += 'SimulationStatus'
        $counts = 'ExpectedLocations', 'CompletedLocations', 'FailedLocations'
        if ($dlpStatus) {
            $typeName = 'PurviewPortal.DlpCompliancePolicyStatus'
        }
        else {
            $typeName = 'PurviewPortal.DlpCompliancePolicyDiagnostics'
            $flags = @('IsSimulationPolicy')
            $counts += 'MatchedItemsCount', 'TotalItemsCount'
            $dates = @('LastStatusUpdateTime')
            $availability = $opaqueRowFields
        }
    }
    else {
        $typeName = 'PurviewPortal.AutoSensitivityLabelPolicyStatus'
        # Admin distribution diagnostics can contain non-JSON strings resembling envelopes.
        if ($detail) { $opaqueRowFields = @('DistributionResults') }
        $states += 'TestModeStatus', 'TestModeVerdict', 'LastSimulationPolicyVersion'
        $flags = @('Enabled')
        $counts = 'ItemsMatchedDuringTestMode', 'PendingItemsCount', 'CompletedItemsCount',
            'FailedItemsCount', 'CompletedItemsCountInInterval'
        $dates = @('LastSimulationCompletionDate')
    }

    if ($detail) {
        foreach ($field in '@adminapi.warnings', '@odata.warnings') {
            $warnings = $Response.$field
            if ($null -ne $warnings -and ($warnings -isnot [array] -or $warnings.Length)) {
                throw 'Unexpected policy detail warnings.'
            }
        }
    }
    $records = @(Resolve-PurviewPolicyCollection -Response $Response -ResourceName $ResourceName `
        -ResultCodeMode StrictReport -OpaqueRowFields $opaqueRowFields -Detail:$detail -StrictCounts:$detail)
    $seen = [Collections.Generic.HashSet[string]]::new()
    $fields = $states + $flags + $counts + $dates
    # Buffer projections so a malformed nonmatching row invalidates the entire report.
    $results = foreach ($record in $records) {
        $guid = Get-PurviewComplianceAssignedGuid -Value $record.Guid
        if (-not $guid -or $record.Name -isnot [string] -or
            [string]::IsNullOrWhiteSpace($record.Name) -or $record.Name -match '[\p{Cc}\p{Zl}\p{Zp}]') {
            if ($dlpStatus) { throw 'DLP policy status requires a valid policy GUID and name.' }
            throw 'Policy reporting requires a unique assigned GUID and a nonblank name per record.'
        }
        if ($detail -and ($guid -ne $DetailGuid -or
            ($null -ne $record.ExchangeObjectId -and (Get-PurviewComplianceAssignedGuid -Value $record.ExchangeObjectId) -ne $guid))) {
            throw 'Mismatched policy detail.'
        }
        if (-not $seen.Add($guid)) { throw 'Policy reporting requires a unique assigned GUID per record.' }
        $properties = if ($record -is [Collections.IDictionary]) { $record.psbase.Keys }
        else { $record.PSObject.Properties.Name }
        $row = [ordered]@{ PSTypeName = $typeName; Name = $record.Name; Guid = $guid }
        foreach ($field in $fields) {
            if ($field -notin $properties) {
                if ($dlpStatus) { $row[$field] = $null }
                continue
            }
            $value = $record.$field
            if ($null -ne $value) {
                $valid = if ($field -in $counts) {
                    ($value -is [int] -or $value -is [long]) -and $value -ge 0
                }
                elseif ($field -in $flags) { $value -is [bool] }
                elseif ($field -in $dates) {
                    Test-PurviewPolicyReportDate -Value $value
                }
                else {
                    $value -is [string] -and $value -notmatch '[\p{Cc}\p{Zl}\p{Zp}]' -and
                        (-not $dlpStatus -or -not [string]::IsNullOrWhiteSpace($value))
                }
                if (-not $valid) {
                    if ($dlpStatus -and $field -in $counts) { throw "Invalid DLP policy location count '$field'." }
                    if ($dlpStatus) { throw "Invalid DLP policy status field '$field'." }
                    throw "Invalid policy report field '$field'."
                }
            }
            $row[$field] = $value
        }
        foreach ($field in $availability) {
            $value = $record.$field
            $row["${field}Availability"] = if ($field -notin $properties) { 'Absent' }
            elseif ($null -eq $value) { 'Null' }
            elseif (($value -is [string] -and $value.Length -eq 0) -or
                ($value -is [Collections.ICollection] -and $value.psbase.Count -eq 0) -or
                ($value.PSObject.BaseObject -is [Management.Automation.PSCustomObject] -and
                    -not $value.PSObject.Properties.Name)) { 'Empty' }
            else { 'Present' }
        }
        if (-not $Identity -or (Test-PurviewRecordIdentity -Record $record -Identity $Identity -NormalizeGuid `
            -Fields 'Name', 'DisplayName', 'Identity', 'PolicyId', 'Guid', 'ImmutableId', 'Id', 'ExchangeObjectId')) {
            [pscustomobject]$row
        }
    }
    $results
}
