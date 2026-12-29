function Get-PurviewComplianceIdentifier {
    param([object]$Value)

    if ($Value -isnot [string] -and $Value -isnot [guid] -and
        $Value -isnot [int] -and $Value -isnot [long]) {
        return
    }

    $text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($text) -or $text -match '\p{Cc}') {
        return
    }

    $identifier = [guid]::Empty
    if ([guid]::TryParse($text, [ref]$identifier)) {
        if ($identifier -ne [guid]::Empty) {
            return $identifier.ToString()
        }
        return
    }

    return $text
}

function Get-PurviewComplianceConnectionGuard {
    param(
        [string]$TenantId,

        [object]$Epoch = $script:purviewDisconnectEpoch,

        [object]$ConnectionRevision = $script:purviewConnectionRevision,

        [switch]$TrackActiveTenant
    )

    $guard = @{ Epoch = $Epoch; ConnectionRevision = $ConnectionRevision }
    if ($TrackActiveTenant -or [string]::IsNullOrWhiteSpace($TenantId)) {
        $guard.ConnectionTenantId = [string](Resolve-PurviewSessionTenantId)
    }
    return $guard
}

function Test-PurviewComplianceIdentifierMatch {
    param([object[]]$Values, [string]$Target, [switch]$StrictString)

    foreach ($value in $Values) {
        foreach ($candidate in $value) {
            if (($candidate -is [string] -or (-not $StrictString -and $candidate -is [ValueType])) -and
                [string]::Equals([string]$candidate, $Target, [StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }
    }
    return $false
}

function Test-PurviewComplianceEnvelopeJson {
    param([object]$Value)

    if ($Value -isnot [string] -or $Value -notmatch '^\s*[\[{]') {
        return $false
    }
    $initialErrorCount = $global:Error.Count
    $previousError = if ($initialErrorCount -gt 0) { $global:Error[0] }
    $oldestError = if ($initialErrorCount -gt 0) { $global:Error[$initialErrorCount - 1] }
    try {
        # Classify deep inputs as envelopes even when the record decoder will reject them.
        $options = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = [int]::MaxValue }
        $document = [System.Text.Json.JsonDocument]::Parse([string]$Value, $options)
        $document.Dispose()
        return $true
    }
    catch [System.Text.Json.JsonException] {
        Clear-PurviewAuthErrorHistory -Previous $previousError
        # PowerShell evicts the oldest entry when it records an error at capacity.
        if ($global:Error.Count -lt $initialErrorCount) {
            $null = $global:Error.Add($oldestError)
        }
        # Complete bracketed labels can be scalar fields. Truncated or structurally
        # JSON-like envelope strings must never reach identity or error processing.
        if ($Value -notmatch '^\s*(?:\{[^{}\[\]":]*\}|\[[^{}\[\]":]*\])\s*$') {
            throw 'A compliance response envelope could not be decoded.'
        }
        return $false
    }
}

function Test-PurviewComplianceEnvelopeValue {
    param([object]$Value, [switch]$HasIdentity)

    return ($Value -is [System.Collections.IList] -or $Value -is [System.Collections.IDictionary] -or
        $Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -or
        (-not $HasIdentity -and $null -eq $Value) -or
        (Test-PurviewComplianceEnvelopeJson -Value $Value))
}

function ConvertFrom-PurviewComplianceEnvelopeJson {
    param([string]$Value, [switch]$AsHashtable, [switch]$PreserveJsonDateStrings)

    $initialErrorCount = $global:Error.Count
    $oldestError = if ($initialErrorCount -gt 0) { $global:Error[$initialErrorCount - 1] }
    try {
        Assert-PurviewJsonDocument -Json $Value -Depth 100
        $dateKind = if ($PreserveJsonDateStrings) { 'String' } else { 'Default' }
        $decoded = ConvertFrom-Json -InputObject $Value -AsHashtable:$AsHashtable -NoEnumerate -Depth 100 -DateKind $dateKind -ErrorAction Stop
        if (-not $AsHashtable -and -not $PreserveJsonDateStrings) {
            Restore-PurviewJsonName -Record $decoded -Json $Value -Depth 100
        }
        return ,$decoded
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        if ($global:Error.Count -lt $initialErrorCount) {
            $null = $global:Error.Add($oldestError)
        }
        throw 'A compliance response envelope could not be decoded.'
    }
}

function ConvertTo-PurviewComplianceInputDictionary {
    param([System.Collections.IDictionary]$Record)

    $properties = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $Record.psbase.Keys) {
        if ($key -is [string] -and -not $properties.TryAdd($key, $Record[$key])) {
            throw 'Ambiguous compliance input. Property names must be unique without regard to case.'
        }
    }
    return $properties
}

function Get-PurviewComplianceStableIdentityField {
    param([string[]]$ResourceIdProperty)

    return @('Identity', 'Guid') + @($ResourceIdProperty | Where-Object { $_ }) + @('ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id')
}

function Get-PurviewComplianceAssignedRuleIdentifier {
    param([object]$Record, [string[]]$StableFields, [switch]$IdentityIsDisplayName, [switch]$AllowEmptyIdentity)

    $assigned = @{}
    foreach ($field in $StableFields) {
        $value = $Record.$field
        if ($null -eq $value) {
            continue
        }
        if ($AllowEmptyIdentity -and $field -eq 'Identity' -and
            (($value -is [string] -and [string]::IsNullOrWhiteSpace($value)) -or
             (($value -is [guid] -or $value -is [string]) -and [string]$value -eq [guid]::Empty.ToString()))) {
            continue
        }
        $identifier = Get-PurviewComplianceIdentifier -Value $value
        if (-not $identifier) {
            throw 'A compliance rule contains an invalid assigned identifier.'
        }
        if ($field -ne 'Identity' -or (-not $IdentityIsDisplayName -and (Get-PurviewComplianceAssignedGuid -Value $value))) {
            $assigned[$field] = $identifier
        }
    }
    return $assigned
}

function Get-PurviewCompliancePolicyId {
    param([object]$Record)

    # These two fields identify the same policy. Other stable IDs can be distinct.
    foreach ($value in $Record.PolicyId, $Record.PolicyGuid) {
        if ($null -ne $value -and $value -isnot [string] -and $value -isnot [guid] -and
            $value -isnot [int] -and $value -isnot [long]) {
            throw 'Conflicting compliance policy identifiers. PolicyId and PolicyGuid must be scalar identifiers.'
        }
    }
    $policyId = Get-PurviewComplianceIdentifier -Value $Record.PolicyId
    $policyGuid = Get-PurviewComplianceIdentifier -Value $Record.PolicyGuid
    if ($policyId -and $policyGuid -and $policyId -ne $policyGuid) {
        throw 'Conflicting compliance policy identifiers.'
    }
    return ($policyId ?? $policyGuid)
}

function Test-PurviewComplianceRecordIdentity {
    param([object]$Record, [string]$Identity, [string[]]$StableFields)

    foreach ($field in $StableFields) {
        $value = Get-PurviewComplianceIdentifier -Value $Record.$field
        if ($value -and [string]::Equals($value, $Identity, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Test-PurviewComplianceRuleDisplayIdentity {
    param([object]$Record, [string]$Identity, [switch]$HasAssignedIdentity)

    # Only the canonical name can verify a name lookup when assigned identifiers are present.
    $fields = if ($HasAssignedIdentity) { 'Name' } else { 'Name', 'Identity', 'DisplayName' }
    return (Test-PurviewComplianceRecordIdentity -Record $Record -Identity $Identity -StableFields $fields)
}

function Get-PurviewComplianceEnvelopeInfo {
    param(
        [object]$Record,
        [string[]]$StableIdentityField = @(Get-PurviewComplianceStableIdentityField),

        [switch]$TreatNullAsEnvelope
    )

    $properties = if ($Record -is [System.Collections.IDictionary]) { $Record.psbase.Keys } else { $Record.PSObject.Properties.Name }
    $identityFields = $StableIdentityField + @('ScopeId', 'SegmentId', 'PolicyId', 'RuleId', 'PolicyGuid', 'Name', 'DisplayName')
    $hasIdentity = $identityFields.Where({ $_ -in $properties }, 'First').Count -gt 0
    $envelopeFields = @(
        foreach ($field in $properties) {
            if ($field -in 'value', 'ResultData' -and
                (Test-PurviewComplianceEnvelopeValue -Value $Record.$field -HasIdentity:($hasIdentity -and -not $TreatNullAsEnvelope))) {
                $field
            }
        }
    )
    return @{ HasIdentity = $hasIdentity; Fields = $envelopeFields }
}

function Get-PurviewComplianceRecordOwnershipField {
    return @('Policy', 'PolicyId', 'PolicyGuid', 'PolicyName', 'Role', 'RoleAssignee', 'RoleAssigneeName',
        'RoleAssigneeType', 'User', 'SecurityGroup', 'App', 'Computer', 'CustomRecipientWriteScope',
        'Roles', 'Publisher', 'EventType', 'Parent', 'RoleId', 'UserId', 'AdminId', 'UserPrincipalName',
        'PrimarySmtpAddress', 'CustomConfigWriteScope', 'RecipientRelativeWriteScope', 'ExclusiveRecipientWriteScope',
        'ExclusiveConfigWriteScope', 'OrganizationId', 'OrganizationGuid')
}

function Get-PurviewComplianceRecordDisplayField {
    return @('Name', 'DisplayName', 'UnrestrictedName', 'RuleCollectionName')
}

function Assert-PurviewComplianceRecordDisplayField {
    param([object]$Record, [switch]$ValidateDomainName)

    foreach ($field in (Get-PurviewComplianceRecordDisplayField)) {
        if ($null -ne $Record.$field -and ($Record.$field -isnot [string] -or $Record.$field -match '\p{Cc}')) {
            throw 'A compliance record contains an invalid name or display identity.'
        }
    }
    if ($ValidateDomainName) {
        $properties = if ($Record -is [System.Collections.IDictionary]) { $Record.psbase.Keys } else { $Record.PSObject.Properties.Name }
        if ('DomainName' -in $properties -and ($Record.DomainName -isnot [string] -or
            -not (Get-PurviewComplianceIdentifier -Value $Record.DomainName))) {
            throw 'An accepted domain record contains an invalid DomainName.'
        }
    }
}

function Test-PurviewAssignmentPrincipal {
    param([object]$Record)

    # Unused principal fields may be absent, null or blank.
    foreach ($field in 'User', 'RoleAssignee', 'RoleAssigneeName') {
        $value = $Record.$field
        if ($null -ne $value -and ($value -isnot [string] -or $value -match '\p{Cc}')) {
            return $false
        }
    }
    return $true
}

function Resolve-PurviewCompliancePipelineIdentity {
    [CmdletBinding(DefaultParameterSetName = 'Identity')]
    [OutputType([string], [pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity')]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [string[]]$ResourceIdProperty,

        [switch]$PolicyOwnedRule,

        [switch]$ValidatePolicyOwnership,

        [switch]$PreferAssignedGuid,

        [switch]$ValidateRuleIdentity,

        [switch]$ValidateRetentionIdentity,

        [switch]$IncludeSourceField,

        [switch]$ValidateAssignmentPrincipal,

        [switch]$ValidateRecordIdentity,

        [switch]$ValidateDomainName,

        [switch]$IdentityIsDisplayName,

        [switch]$AllowScalarResultData
    )

    if ($PSCmdlet.ParameterSetName -eq 'Identity') {
        if (-not (Get-PurviewComplianceIdentifier -Value $Identity)) {
            throw 'Supply a name or an assigned identity.'
        }
        if ($IncludeSourceField) {
            return [pscustomobject]@{
                Identity = $Identity
                SourceField = $null
                Name = if (-not (Get-PurviewComplianceAssignedGuid -Value $Identity)) { $Identity }
                AssignedGuids = @{}
                PolicyIdentifiers = @()
            }
        }
        return $Identity
    }

    $validateIdentifiers = $ValidateRuleIdentity -or $ValidateRecordIdentity
    $nativeCollection = $validateIdentifiers -and $InputObject -is [System.Collections.IList]
    # Retention accepts single records and envelopes but never a bare array.
    $validateIdentifiers = $validateIdentifiers -or $ValidateRetentionIdentity
    if (-not $nativeCollection -and $InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [System.Collections.IDictionary]) {
        throw 'Supply a single compliance record or response envelope. Pipe records individually to process a collection.'
    }

    $stableFields = @(Get-PurviewComplianceStableIdentityField -ResourceIdProperty $ResourceIdProperty)
    $identityOrder = $stableFields + @('Name', 'DisplayName')
    $opaqueIdFields = @($ResourceIdProperty | Where-Object { $_ }) + @('ImmutableId', 'ImmutableIdentity')
    if ($ValidateRetentionIdentity -and $PolicyOwnedRule) {
        $opaqueIdFields += 'ExchangeObjectId', 'Id'
    }
    elseif ($validateIdentifiers -and -not $ValidateRetentionIdentity) {
        $opaqueIdFields += 'ExchangeObjectId', 'Guid', 'Id'
    }
    $opaqueIdOrder = $opaqueIdFields + $identityOrder.Where({ $_ -notin $opaqueIdFields })
    $assignedGuidFields = $stableFields + @('ScopeId', 'SegmentId', 'PolicyId', 'RuleId')
    if ($IdentityIsDisplayName) {
        # Only the validated assigned fields below can verify a connector or remote domain.
        $assignedGuidFields = @()
    }
    elseif ($PolicyOwnedRule) {
        $assignedGuidFields = $stableFields
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $InputObject = ConvertTo-PurviewComplianceInputDictionary -Record $InputObject
    }
    if (Test-PurviewComplianceAdminError -Response $InputObject) {
        throw 'The compliance input contains an error response.'
    }
    $envelopeIdentityFields = $stableFields
    if ($ValidateRecordIdentity) {
        $envelopeIdentityFields = $stableFields + @(Get-PurviewComplianceRecordDisplayField) + @(Get-PurviewComplianceRecordOwnershipField)
        if ($ValidateDomainName) { $envelopeIdentityFields += 'DomainName' }
    }
    elseif ($ValidateRuleIdentity) {
        $envelopeIdentityFields += 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName'
    }
    $envelope = if (-not $nativeCollection) {
        Get-PurviewComplianceEnvelopeInfo -Record $InputObject -StableIdentityField $envelopeIdentityFields
    }
    $properties = if ($InputObject -is [System.Collections.IDictionary]) { $InputObject.psbase.Keys } else { $InputObject.PSObject.Properties.Name }
    $hasResultData = 'ResultData' -in $properties -and -not (
        $AllowScalarResultData -and $envelope.HasIdentity -and -not $envelope.Fields.Count -and $InputObject.ResultData -is [string])
    if ($envelope.Fields.Count -gt 1 -or ($envelope.HasIdentity -and ($envelope.Fields.Count -or ($validateIdentifiers -and $hasResultData))) -or
        (($ValidatePolicyOwnership -or $validateIdentifiers) -and 'value' -in $properties -and $hasResultData)) {
        throw 'Ambiguous compliance input. Supply a record or an envelope containing records.'
    }

    $records = @($InputObject)
    if ($envelope.Fields.Count) {
        $collection = $InputObject.($envelope.Fields[0])
        if ($collection -is [string]) {
            if ($validateIdentifiers) {
                throw 'Supply decoded compliance records or a native response envelope.'
            }
            $collection = ConvertFrom-PurviewComplianceEnvelopeJson -Value $collection -AsHashtable -PreserveJsonDateStrings
        }
        if ($null -ne $collection -and $collection -isnot [System.Collections.IList]) {
            throw 'A compliance response envelope must contain a collection of records.'
        }
        $records = $collection
    }

    $seenIdentifiers = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($validateIdentifiers) {
        $seenDisplayIdentities = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $seenFallbackIdentities = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    $targets = foreach ($record in $records) {
        if ($null -eq $record -or
            ($record -is [System.Collections.IEnumerable] -and $record -isnot [System.Collections.IDictionary])) {
            throw 'A compliance response envelope must contain individual records.'
        }
        if (($envelope.Fields.Count -or $nativeCollection) -and $record -is [System.Collections.IDictionary]) {
            $record = ConvertTo-PurviewComplianceInputDictionary -Record $record
        }
        if ($envelope.Fields.Count -and (Test-PurviewComplianceAdminError -Response $record)) {
            throw 'The compliance input contains an error response.'
        }

        if ((Test-PurviewComplianceEnvelopeValue -Value $record.ResultData -HasIdentity) -or
            (Test-PurviewComplianceEnvelopeValue -Value $record.value -HasIdentity)) {
            throw 'A compliance response envelope must contain records without nested envelopes.'
        }
        if ($ValidatePolicyOwnership -or $validateIdentifiers) {
            $recordProperties = if ($record -is [System.Collections.IDictionary]) { $record.psbase.Keys } else { $record.PSObject.Properties.Name }
            if ('ResultData' -in $recordProperties -and -not ($AllowScalarResultData -and $record.ResultData -is [string])) {
                throw 'Invalid compliance response envelope.'
            }
        }
        if ('PolicyId' -in $ResourceIdProperty -and 'PolicyGuid' -in $ResourceIdProperty) {
            $null = Get-PurviewCompliancePolicyId -Record $record
        }
        if ($ValidatePolicyOwnership -and -not (Test-PurviewComplianceRulePolicy -Rule $record)) {
            throw 'Conflicting compliance rule policy ownership.'
        }

        if ($ValidateRecordIdentity -or $ValidateRetentionIdentity) {
            Assert-PurviewComplianceRecordDisplayField -Record $record -ValidateDomainName:$ValidateDomainName
        }
        if ($ValidateAssignmentPrincipal -and -not (Test-PurviewAssignmentPrincipal -Record $record)) {
            throw 'Invalid management role assignment principal.'
        }
        if ('UserPrincipalName' -in $ResourceIdProperty) {
            Assert-PurviewCaseAdminPrincipal -Record $record
        }
        $ruleIdentifiers = if ($validateIdentifiers) {
            Get-PurviewComplianceAssignedRuleIdentifier -Record $record -StableFields $stableFields -IdentityIsDisplayName:$IdentityIsDisplayName -AllowEmptyIdentity:$ValidateRetentionIdentity
        }
        $candidateFields = $identityOrder
        if ('RulePackageId' -in $ResourceIdProperty) {
            # Exchange returns the custom package identity as an opaque DN.
            $candidateFields = 'RulePackageId', 'Guid', 'ExchangeObjectId', 'ImmutableIdentity', 'ImmutableId', 'Id',
                'Identity', 'RuleCollectionName', 'Name', 'DisplayName', 'UnrestrictedName'
        }
        elseif ($IdentityIsDisplayName) {
            $candidateFields = $opaqueIdOrder
        }
        elseif ($PreferAssignedGuid -or $ResourceIdProperty) {
            $guidField = $stableFields.Where({
                Get-PurviewComplianceAssignedGuid -Value $record.$_
            }, 'First')
            if (-not $guidField.Count) {
                $candidateFields = $opaqueIdOrder
            }
            elseif ($PreferAssignedGuid) {
                $candidateFields = $guidField + $identityOrder
            }
        }
        $resolved = foreach ($field in $candidateFields) {
            $candidate = Get-PurviewComplianceIdentifier -Value $record.$field
            if ($candidate) {
                [pscustomobject]@{ Identity = $candidate; SourceField = $field }
                break
            }
        }
        if (-not $resolved) {
            throw 'The compliance input contains a record without an identity.'
        }
        if ($validateIdentifiers) {
            # Shared aliases within one record are valid. Across records they make the target ambiguous.
            $aliases = [string[]](@($ruleIdentifiers.psbase.Values) + $resolved.Identity)
            foreach ($identifier in [System.Collections.Generic.HashSet[string]]::new($aliases, [StringComparer]::OrdinalIgnoreCase)) {
                if (-not $seenIdentifiers.Add($identifier)) {
                    throw 'Ambiguous compliance response. Multiple records have the same rule identity.'
                }
            }
            $usesFallback = -not $ruleIdentifiers.ContainsKey($resolved.SourceField)
            if ($usesFallback -and $ValidateRetentionIdentity -and $PolicyOwnedRule -and
                (Get-PurviewCompliancePolicyIdentifier -Record $record)) {
                throw 'A policy-scoped retention rule requires an assigned rule identifier.'
            }
            if ($usesFallback -and $seenDisplayIdentities.Contains($resolved.Identity)) {
                throw 'Ambiguous compliance response. A fallback identity matches another record.'
            }
            foreach ($field in (@('Identity') + @(Get-PurviewComplianceRecordDisplayField))) {
                if ($ruleIdentifiers.ContainsKey($field)) {
                    continue
                }
                $displayIdentity = Get-PurviewComplianceIdentifier -Value $record.$field
                if ($displayIdentity -and $seenFallbackIdentities.Contains($displayIdentity)) {
                    throw 'Ambiguous compliance response. A fallback identity matches another record.'
                }
                if ($displayIdentity) {
                    $null = $seenDisplayIdentities.Add($displayIdentity)
                }
            }
            if ($usesFallback) {
                $null = $seenFallbackIdentities.Add($resolved.Identity)
            }
        }
        elseif (-not $seenIdentifiers.Add($resolved.Identity)) {
            throw 'Ambiguous compliance response. Multiple records resolve to the same target.'
        }
        if ($IncludeSourceField) {
            $assignedGuids = @{}
            foreach ($field in $assignedGuidFields) {
                # Assigned immutable and resource-specific identifiers can be opaque strings.
                $assigned = if ($field -in $ResourceIdProperty -or $field -in 'ImmutableIdentity', 'ImmutableId') {
                    Get-PurviewComplianceIdentifier -Value $record.$field
                }
                else {
                    Get-PurviewComplianceAssignedGuid -Value $record.$field
                }
                if ($assigned) {
                    $assignedGuids[$field] = $assigned
                }
            }
            if ($PolicyOwnedRule) {
                if ($record.Name -is [string] -and -not [string]::IsNullOrWhiteSpace($record.Name)) {
                    $assignedGuids.Name = $record.Name
                }
                $ruleId = Get-PurviewComplianceIdentifier -Value $record.RuleId
                if ($ruleId) {
                    $assignedGuids.RuleId = $ruleId
                }
            }
            if ($validateIdentifiers) {
                foreach ($field in $ruleIdentifiers.psbase.Keys) {
                    $assignedGuids[$field] = $ruleIdentifiers[$field]
                }
            }
            $resolved = [pscustomobject]@{
                Identity = $resolved.Identity
                SourceField = $resolved.SourceField
                Name = if ($record.Name -is [string]) { $record.Name }
                AssignedGuids = $assignedGuids
                PolicyIdentifiers = @(if ($PolicyOwnedRule) { Get-PurviewCompliancePolicyIdentifier -Record $record })
            }
            $resolved
        }
        else {
            $resolved.Identity
        }
    }
    $targets
}

function Get-PurviewComplianceCommandParameter {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters,

        [hashtable]$ParameterMap = @{},

        [string[]]$JsonParameter,

        [string[]]$ReservedParameter,

        [string[]]$AllowAdditionalParameter,

        [hashtable]$ParameterValue = @{}
    )

    $localParameters = @('AdditionalParameters', 'InputObject', 'TenantId', 'PassThru', 'WhatIf', 'Confirm') +
        [System.Management.Automation.PSCmdlet]::CommonParameters +
        [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
    $parameters = @{}
    foreach ($key in $BoundParameters.psbase.Keys) {
        if ($key -in $localParameters) {
            continue
        }
        $commandKey = $ParameterMap[$key] ?? $key
        $parameters[$commandKey] = if ($ParameterValue.ContainsKey($key)) {
            $ParameterValue[$key]
        }
        else {
            # Preserve arrays, including empty arrays and single-element role lists.
            ,$BoundParameters[$key]
        }
    }

    $reservedNames = @('Identity', 'Name', 'CmdletName', 'CmdletInput', 'Parameters', 'AdditionalHeaders', 'ExcludeDefaultHeaders', 'UseExchangeAdmin', 'RefererPath', 'ClientPage', 'WebSession', 'RawResponse', 'PreserveJsonArray') +
        $localParameters + @($Command.Parameters.psbase.Keys) + @($Command.Parameters.psbase.Values.Aliases) +
        @($ParameterMap.psbase.Values) + @($BoundParameters.psbase.Keys) + $ReservedParameter
    $additionalParameters = $BoundParameters['AdditionalParameters'] ?? @{}
    foreach ($entry in $additionalParameters.GetEnumerator()) {
        if ($entry.Key -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.Key) -or $entry.Key -match '\p{Cc}' -or $entry.Key -ne $entry.Key.Trim()) {
            throw 'AdditionalParameters keys must be nonblank parameter names without surrounding whitespace.'
        }
        if (($entry.Key -in $reservedNames -and $entry.Key -notin $AllowAdditionalParameter) -or
            $BoundParameters.ContainsKey($entry.Key) -or $parameters.ContainsKey($entry.Key)) {
            throw 'AdditionalParameters contains a duplicate or reserved parameter name. Use the typed parameters when available.'
        }
        $parameters[$entry.Key] = $entry.Value
    }

    foreach ($key in $JsonParameter) {
        if (-not $parameters.ContainsKey($key)) {
            continue
        }
        try {
            $options = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 20 }
            $document = [System.Text.Json.JsonDocument]::Parse([string]$parameters[$key], $options)
            $document.Dispose()
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            throw 'A compliance command parameter requires valid JSON with a maximum depth of 20.'
        }
    }

    $null = ConvertTo-PurviewRequestJson -InputObject $parameters -Depth 20 -Description 'compliance command parameters'
    return $parameters
}

function Select-PurviewComplianceRule {
    param($Response, [string]$Identity, [string]$Policy, [switch]$RequireUniqueAssignedIds)

    if ($Identity) {
        $Identity = Get-PurviewComplianceIdentifier -Value $Identity
        if (-not $Identity) { throw 'Specify a valid rule identity.' }
    }
    if ($Policy) {
        $Policy = Get-PurviewComplianceIdentifier -Value $Policy
        if (-not $Policy) { throw 'Specify a valid policy identity.' }
    }

    # A policy may have multiple aliases. A rule identifier must be scalar.
    $records = @(Get-PurviewComplianceAdminRecord -Response $Response -ResourceIdProperty 'RuleId')
    $stableFields = @(Get-PurviewComplianceStableIdentityField -ResourceIdProperty 'RuleId')
    $identityFields = $stableFields + @('Name', 'DisplayName')
    if ($RequireUniqueAssignedIds) {
        $seenIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    foreach ($record in $records) {
        foreach ($field in $identityFields) {
            if ($null -ne $record.$field -and $record.$field -isnot [string] -and
                $record.$field -isnot [int] -and $record.$field -isnot [long] -and $record.$field -isnot [guid]) {
                throw 'A compliance rule contains a non-scalar identity or display name.'
            }
        }
        # Set and Remove send only Identity, so a policy filter cannot disambiguate a reused ID.
        if ($RequireUniqueAssignedIds) {
            $recordIds = foreach ($field in $stableFields) {
                if ($field -eq 'Identity') { Get-PurviewComplianceAssignedGuid -Value $record.Identity }
                else { Get-PurviewComplianceIdentifier -Value $record.$field }
            }
            foreach ($id in ($recordIds | Sort-Object -Unique)) {
                if (-not $seenIds.Add($id)) {
                    throw 'Ambiguous rule identity. Multiple retention rules share an assigned identifier.'
                }
            }
        }
    }
    $matchesForPolicy = @($records | Where-Object {
        $record = $_
        $values = if ($Identity) {
            foreach ($field in $identityFields) { Get-PurviewComplianceIdentifier -Value $record.$field }
        }
        (-not $Identity -or (Test-PurviewComplianceIdentifierMatch -Target $Identity -Values $values)) -and
        (-not $Policy -or (Test-PurviewComplianceIdentifierMatch -Target $Policy -Values @(
            foreach ($alias in @($record.Policy, $record.PolicyId, $record.PolicyName, $record.PolicyGuid)) {
                foreach ($value in $alias) { Get-PurviewComplianceIdentifier -Value $value }
            }
        )))
    })
    if ($Identity -and $matchesForPolicy.Count -gt 1) {
        throw 'Ambiguous rule identity. Specify a unique rule ID or narrow the policy filter.'
    }
    $matchesForPolicy
}

function Get-PurviewComplianceAdminRecord {
    param(
        [object]$Response,

        [switch]$IncludeEnvelope,

        [string[]]$ResourceIdProperty,

        [switch]$RequireRecordIdentity,

        [switch]$InsideEnvelope
    )

    $stableFields = @(Get-PurviewComplianceStableIdentityField -ResourceIdProperty $ResourceIdProperty)
    $isCollection = $Response -is [System.Collections.IList]
    foreach ($item in $Response) {
        if ($null -eq $item) {
            continue
        }
        if ($item -is [string] -and -not (Test-PurviewComplianceEnvelopeJson -Value $item)) {
            if ($RequireRecordIdentity) {
                throw 'A compliance response envelope must contain individual records.'
            }
            continue
        }
        if ($RequireRecordIdentity) {
            # Keep each member intact so PowerShell cannot enumerate a nested array.
            $decoded = ,$item
            if ($item -is [string]) {
                $decoded[0] = ConvertFrom-PurviewComplianceEnvelopeJson -Value $item
            }
        }
        else {
            $decoded = if ($item -is [string]) { ,(ConvertFrom-PurviewComplianceEnvelopeJson -Value $item) } else { ,$item }
        }
        foreach ($payload in $decoded) {
            if ($payload -is [System.Collections.IList]) {
                if ($RequireRecordIdentity -and $isCollection) {
                    throw 'A compliance response envelope must contain individual records without nested collections.'
                }
                Get-PurviewComplianceAdminRecord -Response $payload -IncludeEnvelope:$IncludeEnvelope -ResourceIdProperty $ResourceIdProperty -RequireRecordIdentity:$RequireRecordIdentity
                continue
            }

            $envelope = Get-PurviewComplianceEnvelopeInfo -Record $payload -StableIdentityField $stableFields -TreatNullAsEnvelope:$RequireRecordIdentity
            if ($envelope.Fields.Count -gt 1) {
                throw 'Ambiguous compliance response. Multiple response envelopes are present.'
            }
            if ($envelope.HasIdentity -and $envelope.Fields.Count) {
                $nested = $payload.($envelope.Fields[0])
                # A write acknowledgement can carry its assigned identity and an empty result list.
                if (-not ($IncludeEnvelope -and $nested -is [System.Collections.IList] -and $nested.Count -eq 0)) {
                    throw 'Ambiguous compliance response. A record also contains a response envelope.'
                }
            }
            if ($RequireRecordIdentity -and $envelope.Fields.Count -and ($isCollection -or $InsideEnvelope)) {
                throw 'A compliance response envelope must contain records without nested envelopes.'
            }
            if (($IncludeEnvelope -or $envelope.Fields.Count -eq 0) -and
                ($payload -is [System.Collections.IDictionary] -or
                    $payload.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject])) {
                if ('PolicyId' -in $ResourceIdProperty -and 'PolicyGuid' -in $ResourceIdProperty) {
                    $null = Get-PurviewCompliancePolicyId -Record $payload
                }
                if (-not $IncludeEnvelope) {
                    $properties = if ($payload -is [System.Collections.IDictionary]) { $payload.psbase.Keys } else { $payload.PSObject.Properties.Name }
                    $recordProperties = @($properties).Where({
                        $null -ne $_ -and ($_ -notin 'value', 'ResultData' -or
                            $payload.$_ -isnot [string] -or -not [string]::IsNullOrWhiteSpace($payload.$_))
                    }, 'First')
                    if (-not $recordProperties.Count) {
                        if ($RequireRecordIdentity) {
                            throw 'The compliance response contains a record without an identity.'
                        }
                        continue
                    }
                }
                if ($RequireRecordIdentity) {
                    $null = Resolve-PurviewCompliancePipelineIdentity -InputObject $payload -ResourceIdProperty $ResourceIdProperty
                }
                $payload
            }
            elseif ($RequireRecordIdentity -and -not $envelope.Fields.Count) {
                throw 'A compliance response envelope must contain individual records.'
            }
            foreach ($field in $envelope.Fields) {
                Get-PurviewComplianceAdminRecord -Response $payload.$field -IncludeEnvelope:$IncludeEnvelope -ResourceIdProperty $ResourceIdProperty -RequireRecordIdentity:$RequireRecordIdentity -InsideEnvelope
            }
        }
    }
}

function Test-PurviewComplianceAdminErrorData {
    param([object]$Value, [int]$Depth = 0)

    if ($null -eq $Value) {
        return $false
    }
    if ($Depth -ge 100) {
        return $true
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $members = $Value.psbase.Values
    }
    elseif ($Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
        $members = @(foreach ($property in $Value.PSObject.Properties) { ,$property.Value })
    }
    elseif ($Value -is [System.Collections.IList]) {
        $members = $Value
    }
    else {
        return -not [string]::IsNullOrWhiteSpace([string]$Value)
    }

    foreach ($member in $members) {
        if (Test-PurviewComplianceAdminErrorData -Value $member -Depth ($Depth + 1)) {
            return $true
        }
    }
    return $false
}

function Test-PurviewComplianceAdminError {
    param([object]$Response, [int]$JsonDepth = 0, [int]$Depth = 0, [switch]$ErrorDetail,
        [switch]$DlpPolicyInventory)

    if ($Depth -ge 100) {
        return $true
    }
    if ($Response -is [array] -and $Response.GetType().GetElementType().IsPrimitive) {
        return $false
    }
    # Only a top-level inventory array or its envelope's immediate collection contains policy rows.
    $dlpRows = $DlpPolicyInventory -and $Response -is [array]
    foreach ($payload in $Response) {
        # JSON arrays can contain large numbers of boxed primitives.
        if ($null -eq $payload -or $payload -is [ValueType]) {
            continue
        }
        if ($payload -is [string]) {
            if (Test-PurviewComplianceEnvelopeJson -Value $payload) {
                # Fail closed when the payload exceeds the encoded JSON depth limit.
                if ($JsonDepth -ge 4 -or (Test-PurviewComplianceAdminError -Response (ConvertFrom-PurviewComplianceEnvelopeJson -Value $payload) -JsonDepth ($JsonDepth + 1) -Depth ($Depth + 1))) {
                    return $true
                }
            }
            continue
        }
        if ($payload -is [System.Collections.IList]) {
            if (Test-PurviewComplianceAdminError -Response $payload -JsonDepth $JsonDepth -Depth ($Depth + 1) -ErrorDetail:$ErrorDetail) {
                return $true
            }
            continue
        }
        if ($payload -isnot [System.Collections.IDictionary] -and
            $payload.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
            continue
        }
        # A transport success may wrap a failed DataInsights command.
        # Nested domain records can have unrelated ResultCode fields.
        if ($null -ne $payload.ResultCode -and ($Depth -eq 0 -or $dlpRows -or $null -ne $payload.ResultData -or $null -ne $payload.value)) {
            $statusCode = [Net.HttpStatusCode]::OK
            if ($payload.ResultCode -in 'Failed', 'Failure', 'Error' -or
                ([Enum]::TryParse([Net.HttpStatusCode], [string]$payload.ResultCode, $true, [ref]$statusCode) -and
                 [int]$statusCode -ge 400 -and [int]$statusCode -lt 600)) {
                return $true
            }
        }
        # Check each object independently so empty ErrorData templates can be ignored.
        $errorFields = [pscustomobject]@{
            ErrorMessage = $payload.ErrorMessage
            Message      = if ($null -ne $payload.ResultStatus) { $payload.Message }
            ResultStatus = $payload.ResultStatus
        }
        if ($payload.ResultStatus -in 'Failed', 'Failure', 'Error' -or
            (Get-PurviewAdminApiErrorMessage -Response $errorFields)) {
            return $true
        }
        $fields = if ($payload -is [System.Collections.IDictionary]) { $payload.psbase.Keys } else { $payload.PSObject.Properties.Name }
        foreach ($field in $fields) {
            if ($field -isnot [string]) {
                continue
            }
            if ($dlpRows -and $field -in 'DistributionResults', 'ErrorMetadata') { continue }
            $value = $payload.$field
            if ($field -in 'error', 'innererror', 'ErrorData', 'Errors' -or ($ErrorDetail -and $field -in 'message', 'code')) {
                if (Test-PurviewComplianceAdminErrorData -Value $value) {
                    return $true
                }
                continue
            }
            if ($Depth -lt 99 -and $value -is [array] -and $value.GetType().GetElementType().IsPrimitive) {
                continue
            }
            if (($value -is [System.Collections.IList] -or $value -is [System.Collections.IDictionary] -or
                    $value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -or
                    ($field -in 'value', 'ResultData' -and $value -is [string])) -and
                (Test-PurviewComplianceAdminError -Response $value -JsonDepth $JsonDepth -Depth ($Depth + 1) -ErrorDetail:($field -eq 'details') `
                    -DlpPolicyInventory:($DlpPolicyInventory -and -not $dlpRows -and $Depth -eq 0 -and $field -in 'value', 'ResultData'))) {
                return $true
            }
        }
    }
    return $false
}

function Get-PurviewComplianceAssignedGuid {
    param([object]$Value)

    $identifier = [guid]::Empty
    if (($Value -is [guid] -or ($Value -is [string] -and $Value -notmatch '\p{Cc}')) -and
        [guid]::TryParse([string]$Value, [ref]$identifier) -and $identifier -ne [guid]::Empty) {
        return $identifier.ToString()
    }
}

function Get-PurviewCompliancePolicyIdentifier {
    param([object]$Record)

    foreach ($field in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName') {
        foreach ($value in $Record.$field) {
            $identifier = Get-PurviewComplianceIdentifier -Value $value
            if ($identifier) {
                [pscustomobject]@{
                    Value = $identifier
                    IsId  = $field -in 'PolicyId', 'PolicyGuid' -or [bool](Get-PurviewComplianceAssignedGuid -Value $identifier)
                }
            }
        }
    }
}

function Test-PurviewComplianceRulePolicy {
    param([object]$Rule, [object[]]$ExpectedIdentifiers, [string]$RequestedPolicy, [switch]$RequireMatch)

    foreach ($field in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName') {
        foreach ($value in $Rule.$field) {
            if ($null -ne $value -and
                ($value -isnot [string] -or -not [string]::IsNullOrWhiteSpace($value)) -and
                -not (Get-PurviewComplianceIdentifier -Value $value)) {
                return $false
            }
        }
    }
    $actual = @(Get-PurviewCompliancePolicyIdentifier -Record $Rule)
    $identifiers = @($ExpectedIdentifiers) + $actual
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($identifier in $identifiers) {
        if ($identifier.IsId) {
            $null = $ids.Add($identifier.Value)
        }
        elseif ($identifier.Value) {
            $null = $names.Add($identifier.Value)
        }
    }
    if ($RequestedPolicy) {
        if ($ids.Contains($RequestedPolicy) -or (Get-PurviewComplianceAssignedGuid -Value $RequestedPolicy)) {
            $null = $ids.Add($RequestedPolicy)
        }
        else {
            $null = $names.Add($RequestedPolicy)
        }
    }
    if ($names.Count -gt 1 -or $ids.Count -gt 1) {
        return $false
    }
    if (-not $RequireMatch) {
        return $true
    }
    foreach ($identifier in $actual) {
        if ($identifier.Value -eq $RequestedPolicy -or $identifier.Value -in $ExpectedIdentifiers.Value) {
            return $true
        }
    }
    return $false
}

function Test-PurviewComplianceFilePlanParent {
    param([string[]]$ActualIdentifiers, [string[]]$ExpectedIdentifiers)

    $matched = $false
    foreach ($actual in $ActualIdentifiers) {
        $actualIsGuid = [bool](Get-PurviewComplianceAssignedGuid -Value $actual)
        foreach ($expected in $ExpectedIdentifiers) {
            if ([bool](Get-PurviewComplianceAssignedGuid -Value $expected) -ne $actualIsGuid) {
                continue
            }
            if (-not [string]::Equals($actual, $expected, [StringComparison]::OrdinalIgnoreCase)) {
                return $false
            }
            $matched = $true
        }
    }
    return (-not $ActualIdentifiers.Count -or $matched)
}

function Get-PurviewComplianceFilePlanParentEvidence {
    param([object]$Record, [string[]]$ExpectedIdentifiers)

    $identifiers = @(
        foreach ($field in 'ParentCategory', 'Category', 'ParentName', 'ParentId') {
            foreach ($value in $Record.$field) {
                if ($null -eq $value -or ($value -is [string] -and [string]::IsNullOrWhiteSpace($value))) {
                    continue
                }

                if ($value -is [System.Collections.IDictionary] -or
                    $value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
                    $structuredIdentifiers = @(
                        foreach ($member in 'Name', 'DisplayName', 'Identity', 'Id', 'Guid', 'ImmutableId') {
                            $memberValue = $value.$member
                            if ($null -eq $memberValue -or ($memberValue -is [string] -and [string]::IsNullOrWhiteSpace($memberValue))) {
                                continue
                            }
                            $identifier = Get-PurviewComplianceIdentifier -Value $memberValue
                            if (-not $identifier) {
                                return
                            }
                            $identifier
                        }
                    )
                    if (-not $structuredIdentifiers.Count -or
                        -not (Test-PurviewComplianceFilePlanParent -ActualIdentifiers $structuredIdentifiers -ExpectedIdentifiers $ExpectedIdentifiers)) {
                        return
                    }
                    $structuredIdentifiers
                    continue
                }

                $identifier = Get-PurviewComplianceIdentifier -Value $value
                if (-not $identifier) {
                    return
                }
                $identifier
            }
        }
    )
    if (Test-PurviewComplianceFilePlanParent -ActualIdentifiers $identifiers -ExpectedIdentifiers $ExpectedIdentifiers) {
        return @{ Identifiers = $identifiers }
    }
}

function Test-PurviewComplianceSearchActionEvidence {
    param(
        [object]$Record,
        [string]$SearchName,
        [string]$Action
    )

    foreach ($field in 'SearchName', 'Action', 'ActionType') {
        $value = $Record.$field
        if ($null -eq $value -or ($value -is [string] -and [string]::IsNullOrWhiteSpace($value))) {
            continue
        }
        $expected = if ($field -eq 'SearchName') { $SearchName } else { $Action }
        if ($value -isnot [string] -or -not [string]::Equals($value, $expected, [StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
    }
    return $true
}

function New-PurviewUccAdminRequest {
    param(
        [string]$RefererPath,
        [string]$ClientPage,
        [string]$TenantId,
        [switch]$UseExchangeAdmin,
        [switch]$IncludeExchangePackageVersion
    )

    $request = @{
        RefererPath = $RefererPath
        ClientPage = $ClientPage
        TenantId = $TenantId
    }
    # Exchange reads keep the package version, while Exchange writes omit both headers.
    if (-not $UseExchangeAdmin -or $IncludeExchangePackageVersion) {
        $request.AdditionalHeaders = @{ 'x-clientpkgversion' = '1.1.722.14' }
    }
    if ($UseExchangeAdmin) {
        $request.UseExchangeAdmin = $true
    }
    else {
        $request.AdditionalHeaders['x-servicetype'] = 'Ucc'
    }
    return $request
}

function Invoke-PurviewComplianceAdminRead {
    param(
        [string]$CmdletName,

        [string]$RefererPath,

        [string]$ClientPage,

        [string]$TenantId,

        [switch]$Raw,

        [System.Collections.IDictionary]$BoundParameters,

        [System.Collections.Specialized.OrderedDictionary]$FilterProperties,

        [string[]]$ResourceIdentityProperties,

        [string[]]$RecordProperties,

        [switch]$AllowValueTypeIdentity,

        [switch]$ValidateRuleOwnership,

        [switch]$ExcludeServiceTypeHeader,

        [switch]$ValidateRecordCollection,

        [switch]$RequireValueArray,

        [switch]$SingletonConfig,

        [switch]$ScalarFilters,

        [switch]$ValidateRecordIdentity,

        [switch]$ValidateDomainName,

        [switch]$IdentityIsDisplayName,

        [switch]$ValidateRuleIdentity,

        [switch]$SkipNullRecord,

        [switch]$AllowScalarResultData,

        [switch]$AllowNestedResultData
    )

    $activeFilters = @($FilterProperties.Keys | Where-Object { $BoundParameters.ContainsKey($_) })
    if ($Raw -and $activeFilters.Count) {
        $filterOptions = ($FilterProperties.Keys | ForEach-Object { "-$_" }) -join ' or '
        throw "-Raw cannot be combined with $filterOptions."
    }

    if ($ValidateRecordIdentity -and 'Identity' -in $activeFilters -and
        -not (Get-PurviewComplianceIdentifier -Value $BoundParameters['Identity'])) {
        throw 'Specify a valid identity.'
    }

    $request = New-PurviewUccAdminRequest -RefererPath $RefererPath -ClientPage $ClientPage -TenantId $TenantId `
        -UseExchangeAdmin:$ExcludeServiceTypeHeader -IncludeExchangePackageVersion
    $response = Invoke-PurviewAdminApiCommand @request -CmdletName $CmdletName -PreserveJsonArray
    if (Test-PurviewComplianceAdminError -Response $response) {
        throw "Purview reported that $CmdletName failed."
    }
    if ($ValidateRecordCollection) {
        if (-not $RecordProperties) {
            $RecordProperties = @(
                $FilterProperties.Values | ForEach-Object { $_ }
                Get-PurviewComplianceStableIdentityField -ResourceIdProperty $ResourceIdentityProperties
            )
        }
        $envelopeIdentityProperties = if ($SingletonConfig -or $ValidateRecordIdentity) {
            if ($SingletonConfig) { Get-PurviewComplianceStableIdentityField }
            Get-PurviewComplianceRecordOwnershipField
            Get-PurviewComplianceRecordDisplayField
        }
        elseif ($ValidateRuleIdentity) {
            @('Policy', 'PolicyId', 'PolicyGuid', 'PolicyName')
        }
        $records = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $RecordProperties `
                -AdditionalEnvelopeIdentityProperties $envelopeIdentityProperties -SkipNullRecord:$SkipNullRecord -RequireValueArray:$RequireValueArray `
                -AllowScalarResultData:$AllowScalarResultData -AllowNestedResultData:$AllowNestedResultData)
    }
    elseif (-not $Raw) {
        $records = @(Get-PurviewComplianceAdminRecord -Response $response -ResourceIdProperty $ResourceIdentityProperties)
    }
    if ($SingletonConfig) {
        if ($records.Count -gt 1) { throw 'Ambiguous configuration response.' }
        foreach ($record in $records) {
            Assert-PurviewSingletonConfig -Record $record -Transport:($CmdletName -eq 'Get-TransportConfig')
        }
    }
    # Validate the entire response, including records excluded by local filters.
    if ($ValidateRuleOwnership -and (-not $Raw -or $ValidateRecordCollection)) {
        foreach ($record in $records) {
            if (-not (Test-PurviewComplianceRulePolicy -Rule $record)) {
                throw 'Conflicting compliance rule policy ownership.'
            }
        }
    }
    if (($ValidateRuleIdentity -or $ValidateRecordIdentity) -and $records.Count) {
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject $records -ResourceIdProperty $ResourceIdentityProperties `
            -PreferAssignedGuid -ValidateRuleIdentity:$ValidateRuleIdentity -ValidatePolicyOwnership:$ValidateRuleIdentity `
            -ValidateAssignmentPrincipal:($CmdletName -eq 'Get-ManagementRoleAssignment') `
            -ValidateRecordIdentity:$ValidateRecordIdentity -ValidateDomainName:$ValidateDomainName `
            -IdentityIsDisplayName:$IdentityIsDisplayName -AllowScalarResultData:$AllowScalarResultData
    }

    if ($Raw) {
        if ($response -is [array]) {
            return ,$response
        }
        return $response
    }

    $explicitGuid = if ('Identity' -in $activeFilters) {
        Get-PurviewComplianceAssignedGuid -Value $BoundParameters['Identity']
    }
    $requireUniqueTarget = $explicitGuid -or ($ValidateRecordIdentity -and ('Identity' -in $activeFilters -or 'Name' -in $activeFilters))
    $assignedFilterFields = @(
        if ($explicitGuid) {
            $displayFields = Get-PurviewComplianceRecordDisplayField
            if ($IdentityIsDisplayName) {
                $displayFields += 'Identity'
            }
            @($FilterProperties['Identity']).Where({ $_ -notin $displayFields })
        }
    )
    $targetMatches = [System.Collections.Generic.List[object]]::new()
    :recordLoop foreach ($record in $records) {
        foreach ($filter in $activeFilters) {
            if ($filter -eq 'Identity' -and $explicitGuid) {
                $matchingField = $assignedFilterFields.Where({
                    (Get-PurviewComplianceAssignedGuid -Value $record.$_) -eq $explicitGuid
                }, 'First')
                if (-not $matchingField.Count) {
                    continue recordLoop
                }
                continue
            }
            $values = foreach ($property in $FilterProperties[$filter]) {
                $value = $record.$property
                if (-not $ScalarFilters -or $value -is [string]) {
                    ,$value
                }
            }
            # File Plan identity filters historically accepted value-type fields.
            $strictString = $filter -ne 'Identity' -or -not $AllowValueTypeIdentity
            if (-not (Test-PurviewComplianceIdentifierMatch -Target $BoundParameters[$filter] -Values $values -StrictString:$strictString)) {
                continue recordLoop
            }
        }
        if ($requireUniqueTarget) {
            $targetMatches.Add($record)
        }
        else {
            $record
        }
    }
    if ($targetMatches.Count -gt 1) {
        throw 'Ambiguous compliance response. Multiple records match the requested identity or name.'
    }
    $targetMatches
}

function Test-PurviewTransportConfigReadback {
    param(
        [object]$Record,

        [hashtable]$Parameters,

        [hashtable]$WriteIdentifiers
    )

    $voicemail = $Record.VoicemailJournalingEnabled
    $ndrTo = $Record.JournalingReportNdrTo
    if (($null -eq $voicemail -and $null -eq $ndrTo) -or
        ($null -ne $voicemail -and $voicemail -isnot [bool]) -or
        ($null -ne $ndrTo -and $ndrTo -isnot [string])) {
        return $false
    }
    if ($Parameters.ContainsKey('VoicemailJournalingEnabled') -and
        ($voicemail -isnot [bool] -or $voicemail -ne $Parameters.VoicemailJournalingEnabled)) {
        return $false
    }
    if ($Parameters.ContainsKey('JournalingReportNdrTo') -and ($ndrTo -isnot [string] -or
            -not [string]::Equals($ndrTo, $Parameters.JournalingReportNdrTo, [StringComparison]::OrdinalIgnoreCase))) {
        return $false
    }
    foreach ($field in $WriteIdentifiers.Keys) {
        if ($null -eq $Record.$field) {
            continue
        }
        $actual = Get-PurviewComplianceIdentifier -Value $Record.$field
        if (-not [string]::Equals($actual, $WriteIdentifiers[$field], [StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
    }
    return $true
}

function Test-PurviewAuditConfigRecord {
    param(
        [object]$Record,
        [hashtable]$Parameters,
        [hashtable]$WriteIdentifiers = @{},
        [switch]$Acknowledgement
    )

    $hasAuditSetting = $false
    foreach ($field in 'UnifiedAuditLogIngestionEnabled', 'AdminAuditLogEnabled', 'AdminAuditLogAgeLimit') {
        $actual = $Record.$field
        if ($null -eq $actual) {
            if (-not $Acknowledgement -and $Parameters.ContainsKey($field)) {
                return $false
            }
            continue
        }
        $hasAuditSetting = $true
        $expectedType = if ($field -eq 'AdminAuditLogAgeLimit') { [string] } else { [bool] }
        if ($actual -isnot $expectedType -or ($Parameters.ContainsKey($field) -and $actual -ne $Parameters[$field])) {
            return $false
        }
    }

    foreach ($field in $WriteIdentifiers.Keys) {
        if ($null -ne $Record.$field -and
            (Get-PurviewComplianceIdentifier -Value $Record.$field) -ne $WriteIdentifiers[$field]) {
            return $false
        }
    }
    return $hasAuditSetting
}

function Test-PurviewComplianceChangeTarget {
    param(
        [object]$Record,
        [string[]]$StableFields,
        [string]$ExpectedIdentity,
        [string]$ExpectedFallbackField,
        [string]$ExpectedName,
        [string]$ExpectedDomainName,
        [hashtable]$ExpectedIdentifiers,
        [switch]$RequireCanonicalName,
        [switch]$IdentityIsDisplayName,
        [switch]$RequireAssignedIdentity,
        [switch]$AllowNameOnly
    )

    $assigned = Get-PurviewComplianceAssignedRuleIdentifier -Record $Record -StableFields $StableFields -IdentityIsDisplayName:$IdentityIsDisplayName
    $isRulePackage = 'RulePackageId' -in $StableFields
    $actualName = if ($Record.Name -is [string] -and -not [string]::IsNullOrWhiteSpace($Record.Name)) { $Record.Name }
    $allowsEmptyName = $isRulePackage -and $Record.Name -is [string] -and $Record.Name.Length -eq 0
    # A sparse acknowledgement may omit the domain. A create readback must confirm it.
    if ($ExpectedDomainName -and (-not $AllowNameOnly -or $null -ne $Record.DomainName) -and
        ($Record.DomainName -isnot [string] -or
            -not [string]::Equals($ExpectedDomainName, $Record.DomainName, [StringComparison]::OrdinalIgnoreCase))) {
        return $false
    }
    # An assigned ID cannot substitute for a required canonical name.
    if ($RequireCanonicalName -and ([string]::IsNullOrWhiteSpace($ExpectedName) -or -not $actualName)) {
        return $false
    }
    if (($null -ne $Record.Name -and -not $actualName -and -not $allowsEmptyName) -or
        ($ExpectedName -and $actualName -and -not [string]::Equals($ExpectedName, $actualName, [StringComparison]::OrdinalIgnoreCase))) {
        return $false
    }
    if (($RequireAssignedIdentity -or -not $RequireCanonicalName) -and (Get-PurviewComplianceAssignedGuid -Value $ExpectedIdentity) -and
        $ExpectedIdentity -notin $assigned.psbase.Values) {
        return $false
    }
    foreach ($field in $ExpectedIdentifiers.psbase.Keys) {
        if ($assigned.ContainsKey($field) -and $assigned[$field] -ne $ExpectedIdentifiers[$field]) {
            return $false
        }
    }
    if ('UserPrincipalName' -in $StableFields) {
        # A display name cannot override a contradictory principal.
        $principal = Get-PurviewComplianceIdentifier -Value $Record.Identity
        if (-not $ExpectedIdentifiers.psbase.Count -and ($principal -or $assigned.psbase.Count)) {
            return ($ExpectedIdentity -eq $principal -or $ExpectedIdentity -in $assigned.psbase.Values)
        }
        if ($principal) { $assigned.Identity = $principal }
        if ($ExpectedIdentity -like '*@*' -and $ExpectedIdentity -notin $assigned.psbase.Values) {
            return $false
        }
    }
    if ($ExpectedIdentifiers.psbase.Count) {
        return (@($assigned.psbase.Values).Where({ $_ -in $ExpectedIdentifiers.psbase.Values }, 'First').Count -gt 0 -or
            ($AllowNameOnly -and -not $assigned.psbase.Count -and $ExpectedName -and $actualName -eq $ExpectedName))
    }
    if ($RequireCanonicalName) {
        return $true
    }
    if (-not $ExpectedIdentity) {
        # An assignment with a server-generated name needs an assigned identifier.
        return $assigned.psbase.Count -gt 0
    }
    if (($IdentityIsDisplayName -or $RequireAssignedIdentity -or 'RoleId' -in $StableFields) -and $actualName) {
        # A display alias cannot override a conflicting canonical name on a direct lookup.
        return ($ExpectedIdentity -in $assigned.psbase.Values -or $ExpectedIdentity -eq $actualName)
    }
    if ($ExpectedFallbackField) {
        return ($ExpectedIdentity -eq (Get-PurviewComplianceIdentifier -Value $Record.$ExpectedFallbackField))
    }

    return ($ExpectedIdentity -in $assigned.psbase.Values -or
        ($isRulePackage -and $ExpectedIdentity -eq (Get-PurviewComplianceIdentifier -Value $Record.RuleCollectionName)) -or
        (Test-PurviewComplianceRuleDisplayIdentity -Record $Record -Identity $ExpectedIdentity -HasAssignedIdentity:($assigned.psbase.Count -gt 0)))
}

function Test-PurviewComplianceAssignmentEvidence {
    param([object]$Record, [hashtable]$ExpectedProperties)

    foreach ($field in $ExpectedProperties.psbase.Keys) {
        $actual = $Record.$field
        if ($null -eq $actual) {
            continue
        }

        $expected = $ExpectedProperties[$field]
        if ($field -eq 'RoleAssigneeType') {
            if ($actual -isnot [string] -or [string]::IsNullOrWhiteSpace($actual) -or
                ($expected -and $actual -notin $expected)) {
                return $false
            }
            continue
        }
        if ($null -eq $expected) {
            # An unused assignee field can be serialized as null or a blank string.
            if ($actual -isnot [string] -or -not [string]::IsNullOrWhiteSpace($actual)) {
                return $false
            }
            continue
        }
        $identifier = Get-PurviewComplianceIdentifier -Value $actual
        if (-not $identifier -or $identifier -ne (Get-PurviewComplianceIdentifier -Value $expected)) {
            return $false
        }
    }
    return $true
}

function Get-PurviewOrganizationConfigField {
    'OrganizationId', 'OrganizationGuid', 'IsDehydrated', 'AuditDisabled', 'MailTipsAllTipsEnabled',
    'MailTipsExternalRecipientsTipsEnabled', 'MailTipsGroupMetricsEnabled', 'MailTipsLargeAudienceThreshold',
    'OAuth2ClientProfileEnabled', 'SendFromAliasEnabled'
}

function Assert-PurviewSingletonConfig {
    param([object]$Record, [switch]$Transport)

    foreach ($field in (@(Get-PurviewComplianceStableIdentityField) + @(Get-PurviewComplianceRecordDisplayField) + @('OrganizationId', 'OrganizationGuid'))) {
        if ($null -ne $Record.$field -and -not (Get-PurviewComplianceIdentifier -Value $Record.$field)) {
            throw 'Invalid configuration identifier.'
        }
    }
    if ($Transport) {
        if (-not (Test-PurviewTransportConfigReadback -Record $Record -Parameters @{} -WriteIdentifiers @{})) {
            throw 'Invalid transport journaling configuration.'
        }
        return
    }
    foreach ($field in Get-PurviewOrganizationConfigField) {
        $value = $Record.$field
        if ($null -eq $value -or $field -in 'OrganizationId', 'OrganizationGuid') {
            continue
        }
        if ($field -eq 'MailTipsLargeAudienceThreshold') {
            if ($value -is [int] -or $value -is [long]) { continue }
        }
        elseif ($value -is [bool]) { continue }
        throw 'Invalid organization configuration setting.'
    }
}

function Assert-PurviewCaseAdminPrincipal {
    param([object]$Record)

    $addresses = @($Record.UserPrincipalName, $Record.PrimarySmtpAddress).Where({ $null -ne $_ })
    foreach ($value in @($Record.User) + $addresses) {
        if ($null -ne $value -and ($value -isnot [string] -or -not (Get-PurviewComplianceIdentifier -Value $value))) {
            throw 'Invalid case administrator principal.'
        }
    }
    foreach ($value in $Record.User, $Record.Identity) {
        if ($value -like '*@*' -and $addresses.Count -and $value -notin $addresses) {
            throw 'Conflicting case administrator addresses.'
        }
    }
    if ($Record.Identity -like '*@*' -and $Record.User -like '*@*' -and $Record.Identity -ne $Record.User) {
        throw 'Conflicting case administrator identities.'
    }
}

function Get-PurviewAdminMutationParameter {
    param(
        [System.Management.Automation.FunctionInfo]$Command,
        [System.Collections.IDictionary]$BoundParameters
    )

    if ($BoundParameters['Raw'] -and $BoundParameters['PassThru']) {
        throw '-Raw cannot be combined with -PassThru.'
    }
    $arguments = @{} + $BoundParameters
    foreach ($key in 'Identity', 'User', 'Raw') { $arguments.Remove($key) }
    foreach ($field in 'Name', 'Parent', 'CustomRecipientWriteScope', 'CustomConfigWriteScope',
        'RecipientRelativeWriteScope', 'ExclusiveRecipientWriteScope', 'ExclusiveConfigWriteScope') {
        if ($arguments.ContainsKey($field) -and -not (Get-PurviewComplianceIdentifier -Value $arguments[$field])) {
            throw "Specify a valid $field."
        }
    }
    if ($arguments.ContainsKey('Recurse')) {
        $arguments.Recurse = $arguments.Recurse.IsPresent
    }
    $reserved = @(Get-PurviewComplianceStableIdentityField) + @(Get-PurviewComplianceRecordDisplayField) +
        @('ExcludeServiceTypeHeader', 'RoleId', 'UserId', 'AdminId', 'User', 'Users', 'UserPrincipalName',
            'PrimarySmtpAddress', 'OrganizationId', 'OrganizationGuid', 'Role', 'RoleAssignee', 'RoleAssigneeName')
    $parameters = Get-PurviewComplianceCommandParameter -Command $Command -BoundParameters $arguments -ReservedParameter $reserved
    if ($Command.Verb -eq 'Set' -and $parameters.psbase.Count -eq 0) {
        throw 'Specify at least one update parameter.'
    }
    if ($Command.Verb -eq 'Remove') { $parameters.Confirm = $false }
    return $parameters
}

function Get-PurviewAdminResourceChange {
    param(
        [System.Management.Automation.FunctionInfo]$Command,
        [System.Collections.IDictionary]$BoundParameters,
        [hashtable]$ConnectionGuard
    )

    $parameters = Get-PurviewAdminMutationParameter -Command $Command -BoundParameters $BoundParameters
    $resource = $Command.Noun.Substring('Purview'.Length)
    $key = 'Identity'
    $resourceIds = @()
    switch ($resource) {
        'ManagementRoleAssignment' {
            $path = '/permissions'
            $page = 'Permissions'
        }
        'ManagementRole' {
            $path = '/settings/purviewpermissions'
            $page = 'purviewpermissions@permission'
            $resourceIds = @('RoleId')
        }
        'EDiscoveryCaseAdmin' {
            $path = '/ediscovery'
            $page = 'ediscovery@scc'
            $resource = 'eDiscoveryCaseAdmin'
            $resourceIds = 'UserId', 'AdminId', 'User', 'UserPrincipalName', 'PrimarySmtpAddress'
            $key = 'User'
        }
        default { throw 'Unsupported Admin API resource.' }
    }

    $create = $Command.Verb -eq 'New'
    $identity = $BoundParameters[$key]
    $targets = if ($create) {
        Resolve-PurviewCompliancePipelineIdentity -Identity $parameters.Name -IncludeSourceField
    }
    elseif ($identity -is [string] -or $identity -is [guid]) {
        Resolve-PurviewCompliancePipelineIdentity -Identity $identity -IncludeSourceField
    }
    else {
        Resolve-PurviewCompliancePipelineIdentity -InputObject $identity -ResourceIdProperty $resourceIds -PreferAssignedGuid `
            -ValidateRecordIdentity -ValidateAssignmentPrincipal:($resource -eq 'ManagementRoleAssignment') -IncludeSourceField
    }

    $settings = @{}
    if ($Command.Verb -in 'New', 'Set') {
        $settings = $parameters.Clone()
        $settings.Remove('Name')
    }
    foreach ($target in $targets) {
        $payload = $parameters.Clone()
        if (-not $create) { $payload[$key] = $target.Identity }
        @{
            CmdletName                     = "$($Command.Verb)-$resource"
            Parameters                     = $payload
            RefererPath                    = $path
            ClientPage                     = $page
            TenantId                       = $BoundParameters['TenantId']
            ConnectionGuard                = $ConnectionGuard
            Raw                            = $BoundParameters['Raw']
            PassThru                       = $BoundParameters['PassThru']
            ReadbackGetter                 = "Get-$($Command.Noun)"
            ResourceIdProperty             = $resourceIds
            ReadbackIdentity               = $target.Identity
            ReadbackInputName              = if ($target.SourceField) { $target.Name }
            ReadbackAssignedGuids          = $target.AssignedGuids
            RequireCanonicalName           = $parameters.ContainsKey('Name')
            RequireVerifiedAcknowledgement = $true
            RequireValueArray              = $true
            ExpectedSettings               = $settings
        }
    }
}

function Test-PurviewAdminSettingEvidence {
    param([object]$Record, [hashtable]$Settings, [switch]$Acknowledgement)

    # A write can return a sparse target. Readback must corroborate the requested settings.
    $fields = if ($Record -is [System.Collections.IDictionary]) { $Record.psbase.Keys } else { $Record.PSObject.Properties.Name }
    foreach ($key in $Settings.psbase.Keys) {
        if ($key -notin $fields) {
            if ($Acknowledgement) { continue }
            return $false
        }
        $actual = $Record.$key
        $expected = $Settings[$key]
        if ($expected -is [bool]) {
            if ($actual -isnot [bool] -or $actual -ne $expected) { return $false }
        }
        elseif ($expected -is [int] -or $expected -is [long]) {
            if (($actual -isnot [int] -and $actual -isnot [long]) -or $actual -ne $expected) { return $false }
        }
        elseif ($expected -is [string]) {
            if ($actual -isnot [string] -or -not [string]::Equals($actual, $expected, [StringComparison]::OrdinalIgnoreCase)) {
                return $false
            }
        }
        elseif ((ConvertTo-Json -InputObject $actual -Compress -Depth 20) -cne (ConvertTo-Json -InputObject $expected -Compress -Depth 20)) {
            return $false
        }
    }
    return $true
}

function Get-PurviewMailFlowChange {
    param(
        [System.Management.Automation.FunctionInfo]$Command,
        [System.Collections.IDictionary]$BoundParameters,
        [hashtable]$ConnectionGuard
    )

    if ($BoundParameters['Raw'] -and $BoundParameters['PassThru']) {
        throw '-Raw cannot be combined with -PassThru.'
    }
    foreach ($field in 'Name', 'DomainName') {
        if ($BoundParameters.ContainsKey($field) -and -not (Get-PurviewComplianceIdentifier -Value $BoundParameters[$field])) {
            throw "Specify a valid Exchange $field."
        }
    }

    # Bind the complete pipeline record before choosing an identifier. Only the resolved scalar goes on the wire.
    $identity = $BoundParameters['Identity']
    $arguments = @{} + $BoundParameters
    $arguments.Remove('Identity')
    $arguments.Remove('Raw')
    # Serialize the switch as a JSON boolean. An absent switch is not an update.
    if ($arguments.ContainsKey('MakeDefault')) {
        if ($arguments.MakeDefault) { $arguments.MakeDefault = $true }
        else { $arguments.Remove('MakeDefault') }
    }
    $reserved = @('Guid', 'Id', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'ExcludeServiceTypeHeader', 'Raw')
    $parameters = Get-PurviewComplianceCommandParameter -Command $Command -BoundParameters $arguments -ReservedParameter $reserved
    if ($Command.Verb -eq 'Set' -and $parameters.psbase.Count -eq 0) {
        throw 'Specify at least one update parameter.'
    }
    if ($Command.Verb -eq 'Remove') {
        $parameters.Confirm = $false
    }

    $resource = $Command.Noun.Substring('Purview'.Length)
    $validateDomainName = $resource -eq 'AcceptedDomain'
    $create = $Command.Verb -eq 'New'
    $targets = if ($create) {
        Resolve-PurviewCompliancePipelineIdentity -Identity $parameters.Name -IncludeSourceField
    }
    elseif ($identity -is [string] -or $identity -is [guid]) {
        Resolve-PurviewCompliancePipelineIdentity -Identity $identity -IncludeSourceField
    }
    else {
        Resolve-PurviewCompliancePipelineIdentity -InputObject $identity -IdentityIsDisplayName -ValidateRecordIdentity -ValidateDomainName:$validateDomainName -IncludeSourceField
    }

    $clientPage = switch ($resource) {
        'AcceptedDomain' { 'AcceptedDomains' }
        'RemoteDomain'   { 'RemoteDomains' }
        'InboundConnector' { 'Connectors' }
        'OutboundConnector' { 'Connectors' }
        default { throw 'Unsupported Exchange mail-flow resource.' }
    }
    foreach ($target in $targets) {
        $payload = $parameters.Clone()
        if (-not $create) {
            $payload.Identity = $target.Identity
        }
        # After a rename the old name can no longer verify the record. Keep assigned IDs as independent evidence.
        $rename = -not $create -and $payload.ContainsKey('Name')
        $byName = $create -or ($rename -and -not $target.AssignedGuids.psbase.Count -and
            -not (Get-PurviewComplianceAssignedGuid -Value $target.Identity))
        @{
            CmdletName                     = "$($Command.Verb)-$resource"
            Parameters                     = $payload
            RefererPath                    = "/mailflow/$($clientPage.ToLowerInvariant())"
            ClientPage                     = $clientPage
            TenantId                       = $BoundParameters['TenantId']
            ConnectionGuard                = $ConnectionGuard
            Raw                            = $BoundParameters['Raw']
            PassThru                       = $BoundParameters['PassThru']
            ReadbackGetter                 = "Get-Purview$resource"
            ReadbackIdentity               = $target.Identity
            ReadbackInputName              = if ($target.SourceField) { $target.Name }
            ReadbackAssignedGuids          = $target.AssignedGuids
            RequireCanonicalName           = $byName
            RequireVerifiedAcknowledgement = $true
            MailFlowAcknowledgement        = $true
            ValidateDomainName             = $validateDomainName
        }
    }
}

function Assert-PurviewPolicyCompletion {
    param($Payload, $Invalid, [int]$RecordCount, [switch]$Report, [switch]$Envelope, [switch]$StrictCounts)

    $properties = if ($Payload -is [Collections.IDictionary]) { $Payload.psbase.Keys }
    else { $Payload.PSObject.Properties.Name }
    if ('LastPage' -in $properties -and ($Payload.LastPage -isnot [bool] -or -not $Payload.LastPage)) {
        throw $Invalid
    }
    if ('ResultStatus' -in $properties -and
        ($Payload.ResultStatus -isnot [string] -or -not $Payload.ResultStatus.Equals('Success'))) {
        throw $Invalid
    }
    foreach ($field in 'HasMorePages', 'HasMore', 'IsTruncated') {
        if ($field -in $properties -and ($Payload.$field -isnot [bool] -or $Payload.$field)) { throw $invalid }
    }
    foreach ($field in '@odata.nextLink', 'NextLink', 'ContinuationToken', 'NextPageToken') {
        $token = $Payload.$field
        if ($null -ne $token -and ($token -isnot [string] -or -not [string]::IsNullOrWhiteSpace($token))) {
            throw $invalid
        }
    }
    foreach ($field in 'RecordCount', 'TotalResultCount', 'TotalCount', '@odata.count') {
        if ($field -notin $properties) { continue }
        $count = $Payload.$field
        if ($count -isnot [int] -and $count -isnot [long]) { throw $Invalid }
        if ($count -eq -1 -and (-not $StrictCounts -or $field -eq 'TotalResultCount')) { continue }
        if ($count -ne $RecordCount) { throw $Invalid }
    }
    $code = $Payload.ResultCode
    if ($Report) {
        if ('ResultCode' -notin $properties) { return }
        # Compare exact wire spellings without numeric or HTTP enum coercion.
        if ($code -isnot [int] -and $code -isnot [long] -and $code -isnot [string]) { throw $Invalid }
        $text = [string]$code
        if ($text.Equals('Success') -or $text.Equals('200') -or ($Envelope -and $text.Equals('204'))) { return }
        throw $Invalid
    }

    # Retention accepts service-specific codes. Compare numerically to catch +206 and 0206.
    if (($null -ne $code -and $code -isnot [int] -and $code -isnot [long] -and $code -isnot [string]) -or
        ($code -is [string] -and $code.Length -ne $code.Trim().Length) -or
        206.0 -eq $code -or $code -in 'PartialContent', 'PartialSuccess') {
        throw $Invalid
    }
}

function Resolve-PurviewPolicyCollection {
    param($Response, [switch]$Detail, [string]$ResourceName = 'RetentionPolicy')

    $invalid = if ($ResourceName -eq 'RetentionPolicy') { 'Invalid or incomplete retention policy collection.' }
    else { 'Invalid or incomplete policy collection.' }
    if ($null -eq $Response) { throw $invalid }
    $ruleReport = $ResourceName -eq 'GetDlpComplianceRule'
    $report = $ruleReport -or $ResourceName -in 'GetAutoSensitivityLabelPolicy', 'GetDlpCompliancePolicy'
    $dlpInventory = $ResourceName -eq 'GetDlpCompliancePolicy'
    $records = @(Resolve-PurviewDataInsightsResult -Response $Response -ResourceName $ResourceName -ValidateRecordEnvelope -DlpPolicyInventory:$dlpInventory)
    if ($Detail) {
        Assert-PurviewCollectionEnvelope -Response $Response -Field 'value'
        if ($records.Count -ne 1) { throw $invalid }
    }
    $collection = $Response
    if ($Response -isnot [array]) {
        $fields = (Get-PurviewComplianceEnvelopeInfo -Record $Response).Fields
        if ($fields.Count -ne 1) { throw $invalid }
        $collection = $Response.($fields[0])
        Assert-PurviewPolicyCompletion -Invalid $invalid -Payload $Response -Report:$report -Envelope -RecordCount $records.Count -StrictCounts:$ruleReport
        if ($Response.ResultCode -eq 204) {
            if ($records.Count) { throw $invalid }
            if ($null -eq $collection -and $fields[0] -eq 'ResultData') { return }
        }
    }
    if ($collection -isnot [array] -or $collection.Length -ne $records.Count) { throw $invalid }
    foreach ($record in $records) {
        Assert-PurviewPolicyCompletion -Invalid $invalid -Payload $record -Report:$report -RecordCount 1 -StrictCounts:$ruleReport
        # DLP row codes were checked in context during the inventory scan.
        if (-not $dlpInventory -and $null -ne $record.ResultCode -and (Test-PurviewComplianceAdminError -Response $record)) { throw $invalid }
    }
    $records
}

function Test-PurviewRecordIdentity {
    param($Record, [string]$Identity, [string[]]$Fields, [switch]$NormalizeGuid)

    $identityGuid = if ($NormalizeGuid) { Get-PurviewComplianceAssignedGuid -Value $Identity }
    foreach ($field in $Fields) {
        $value = $Record.$field
        if ($value -isnot [string] -and $value -isnot [guid]) { continue }
        if ([string]::Equals([string]$value, $Identity, [StringComparison]::OrdinalIgnoreCase) -or
            ($identityGuid -and (Get-PurviewComplianceAssignedGuid -Value $value) -eq $identityGuid)) {
            return $true
        }
    }
    return $false
}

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
    param($Response, [string]$ResourceName, [string]$Identity)

    $states = @('Mode', 'DistributionStatus', 'DistributionSyncStatus')
    $availability = @()
    if ($ResourceName -eq 'GetDlpCompliancePolicy') {
        $typeName = 'PurviewPortal.DlpCompliancePolicyDiagnostics'
        $states += 'SimulationStatus'
        $flag = 'IsSimulationPolicy'
        $counts = 'ExpectedLocations', 'CompletedLocations', 'FailedLocations', 'MatchedItemsCount', 'TotalItemsCount'
        $date = 'LastStatusUpdateTime'
        $availability = 'DistributionResults', 'ErrorMetadata'
    }
    else {
        $typeName = 'PurviewPortal.AutoSensitivityLabelPolicyStatus'
        $states += 'TestModeStatus', 'TestModeVerdict', 'LastSimulationPolicyVersion'
        $flag = 'Enabled'
        $counts = 'ItemsMatchedDuringTestMode', 'PendingItemsCount', 'CompletedItemsCount',
            'FailedItemsCount', 'CompletedItemsCountInInterval'
        $date = 'LastSimulationCompletionDate'
    }

    $records = @(Resolve-PurviewPolicyCollection -Response $Response -ResourceName $ResourceName)
    $seen = [Collections.Generic.HashSet[string]]::new()
    # Buffer projections so a malformed nonmatching row invalidates the entire report.
    $results = foreach ($record in $records) {
        $guid = Get-PurviewComplianceAssignedGuid -Value $record.Guid
        if (-not $guid -or -not $seen.Add($guid) -or $record.Name -isnot [string] -or
            [string]::IsNullOrWhiteSpace($record.Name) -or $record.Name -match '[\p{Cc}\p{Zl}\p{Zp}]') {
            throw 'Policy reporting requires a unique assigned GUID and a nonblank name per record.'
        }
        $properties = if ($record -is [Collections.IDictionary]) { $record.psbase.Keys }
        else { $record.PSObject.Properties.Name }
        $row = [ordered]@{ PSTypeName = $typeName; Name = $record.Name; Guid = $guid }
        foreach ($field in $states + $flag + $counts + $date) {
            if ($field -notin $properties) { continue }
            $value = $record.$field
            if ($null -ne $value) {
                $valid = if ($field -in $counts) {
                    ($value -is [int] -or $value -is [long]) -and $value -ge 0
                }
                elseif ($field -eq $flag) { $value -is [bool] }
                elseif ($field -eq $date) {
                    Test-PurviewPolicyReportDate -Value $value
                }
                else { $value -is [string] -and $value -notmatch '[\p{Cc}\p{Zl}\p{Zp}]' }
                if (-not $valid) { throw "Invalid policy report field '$field'." }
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

function Test-PurviewRetentionLiteral {
    param([string]$Location, [string]$Workload)

    if ($Location -match '[\s\p{Cc}*?]') { return $false }
    if ($Workload -eq 'Exchange') {
        if ($Location.Length -gt 254 -or $Location -notmatch "^([^@]{1,64})@([^@]+)$") { return $false }
        $local = $Matches[1]
        $domain = $Matches[2]
        if ($local -notmatch '^[a-z0-9!#$%&''+/=^_`{|}~-]+(?:\.[a-z0-9!#$%&''+/=^_`{|}~-]+)*$') { return $false }
    }
    else {
        $site = $null
        if (-not [uri]::TryCreate($Location, [UriKind]::Absolute, [ref]$site) -or
            -not $site.IsWellFormedOriginalString() -or $site.Scheme -ne 'https' -or
            $site.HostNameType -ne [UriHostNameType]::Dns -or $site.UserInfo -or $site.Fragment -or
            $Location -match '^https://[^/]*@') { return $false }
        $domain = $site.Host
    }
    $label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?'
    return $domain.Length -le 253 -and $domain -match "^$label(\.$label)+$"
}

function Get-PurviewRetentionBindingMatch {
    param($Bindings, [string]$Location, [string]$Workload)

    if ($Bindings -isnot [array]) { return 'Unknown' }
    # A display label or an ID from a different namespace cannot rule out a match.
    $locationGuid = Get-PurviewComplianceAssignedGuid -Value $Location
    if (-not $locationGuid -and $Workload -ne 'Exchange') {
        # AbsoluteUri omits the default HTTPS port. Keep the caller's spelling for output.
        $site = ([uri]$Location).AbsoluteUri.TrimEnd('/')
    }
    else { $site = $null }
    $result = 'None'
    foreach ($binding in $Bindings) {
        $aliases = @()
        if ($binding -is [string]) { $aliases = @($binding) }
        elseif ($binding -is [Collections.IDictionary] -or
            $binding.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
            $aliases = $binding.Name, $binding.ImmutableIdentity
        }
        $resolved = $false
        foreach ($alias in $aliases) {
            if ($alias -isnot [string] -or $alias -ne $alias.Trim() -or
                -not (Get-PurviewComplianceIdentifier -Value $alias)) { continue }
            if ([string]::Equals($alias, $Location, [StringComparison]::OrdinalIgnoreCase)) { return 'Explicit' }
            if ([string]::Equals($alias, 'All', [StringComparison]::OrdinalIgnoreCase)) {
                $resolved = $true
                if ($result -eq 'None') { $result = 'All' }
                continue
            }
            if (-not $locationGuid -and (Test-PurviewRetentionLiteral -Location $alias -Workload $Workload)) {
                if ($site -and [string]::Equals($site, ([uri]$alias).AbsoluteUri.TrimEnd('/'), [StringComparison]::OrdinalIgnoreCase)) {
                    return 'Explicit'
                }
                $resolved = $true
            }
            if ($locationGuid -and ($aliasGuid = Get-PurviewComplianceAssignedGuid -Value $alias)) {
                if ($locationGuid -eq $aliasGuid) { return 'Explicit' }
                $resolved = $true
            }
        }
        # Only an explicit match can override an unresolved binding.
        if (-not $resolved) { $result = 'Unknown' }
    }
    return $result
}

function Resolve-PurviewRetentionScope {
    param($Record, [string]$Workload, [string]$Location)

    $field = "${Workload}Location"
    $exception = Get-PurviewRetentionBindingMatch -Bindings $Record."${field}Exception" -Location $Location -Workload $Workload
    if ($exception -eq 'Explicit') { return 'Excluded' }
    if ($Record.AdaptiveScopeLocation -isnot [array]) { return 'Unknown' }
    if ($Record.AdaptiveScopeLocation.Length) { return 'Unsupported' }
    if ($exception -ne 'None') { return 'Unknown' }
    switch (Get-PurviewRetentionBindingMatch -Bindings $Record.$field -Location $Location -Workload $Workload) {
        'Explicit' { return 'IncludedExplicitly' }
        'All'      { return 'IncludedByAll' }
        'None'     { return 'NotIncluded' }
        default    { return 'Unknown' }
    }
}

function Get-PurviewRetentionPolicyName {
    param($Record)

    if (-not [string]::IsNullOrWhiteSpace($Record.Name)) { return $Record.Name }
    return $Record.DisplayName
}

function Assert-PurviewRetentionDetailIdentity {
    param($Policy, $Detail)

    $matched = $false
    $hasStableId = $false
    $matchedStableId = $false
    $invalid = 'Retention policy detail does not match the inventory.'
    foreach ($field in 'Name', 'Identity', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'PolicyId') {
        if ($field -eq 'Name') {
            $expected = Get-PurviewRetentionPolicyName -Record $Policy
            $actual = Get-PurviewRetentionPolicyName -Record $Detail
        }
        elseif ($field -eq 'PolicyId') {
            $expected = Get-PurviewCompliancePolicyId -Record $Policy
            $actual = Get-PurviewCompliancePolicyId -Record $Detail
        }
        else {
            $expected = Get-PurviewComplianceIdentifier -Value $Policy.$field
            $actual = Get-PurviewComplianceIdentifier -Value $Detail.$field
        }
        # A non-GUID Identity can be a display name, as in pipeline identity resolution.
        $stable = $field -ne 'Name' -and ($field -ne 'Identity' -or (Get-PurviewComplianceAssignedGuid -Value $expected))
        if ($expected -and $stable) { $hasStableId = $true }
        if ($expected -and $actual) {
            if (-not [string]::Equals($expected, $actual, [StringComparison]::OrdinalIgnoreCase)) { throw $invalid }
            $matched = $true
            if ($stable) { $matchedStableId = $true }
        }
    }
    if (-not $matched -or ($hasStableId -and -not $matchedStableId)) { throw $invalid }
}

function Get-PurviewRetentionLocationAssessment {
    param([string]$Location, [string]$Workload, [string]$TenantId)

    $ErrorActionPreference = 'Stop'
    $guard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $session = $script:purviewPortalSession
    $validate = @{
        ResourceIdProperty = 'PolicyId', 'PolicyGuid'
        ValidateRetentionIdentity = $true
        IncludeSourceField = $true
    }
    $request = New-PurviewUccAdminRequest -TenantId $TenantId `
        -RefererPath '/datalifecyclemanagement/microsoft365/retentionpolicies' `
        -ClientPage 'datalifecyclemanagementretentionpolicies@mip'
    $request.CmdletName = 'Get-RetentionCompliancePolicy'
    $request.PreserveJsonArray = $true
    $request.RequireHttp200 = $true

    try {
        $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionPolicy' -TenantId $TenantId -PreserveJsonArray -RequireHttp200
        Assert-PurviewConnectionNotDisconnected @guard
        $policies = @(Resolve-PurviewPolicyCollection -Response $response)
        if ($policies.Count -eq 0) { return }
        if ($policies.Count -gt 100) { throw 'Retention location lookup supports at most 100 policies.' }
        $targets = @(Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $policies } @validate)

        # List bindings can be empty even for an all-mailboxes policy.
        $details = for ($i = 0; $i -lt $targets.Count; $i++) {
            Assert-PurviewConnectionNotDisconnected @guard
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
            $parameters = @{ Identity = $targets[$i].Identity; DistributionDetail = $true }
            $response = Invoke-PurviewAdminApiCommand @request -Parameters $parameters
            Assert-PurviewConnectionNotDisconnected @guard
            $detail = Resolve-PurviewPolicyCollection -Response $response -Detail
            Assert-PurviewRetentionDetailIdentity -Policy $policies[$i] -Detail $detail
            $detail
        }
        $details = @($details)
        $null = Resolve-PurviewCompliancePipelineIdentity -InputObject @{ value = $details } @validate
        $results = for ($i = 0; $i -lt $policies.Count; $i++) {
            [pscustomobject]@{
                PSTypeName = 'PurviewPortal.RetentionPolicyLocationAssessment'
                Name = Get-PurviewRetentionPolicyName -Record $policies[$i]
                PolicyIdentity = $targets[$i].Identity
                Workload = $Workload
                Location = $Location
                Assessment = Resolve-PurviewRetentionScope -Record $details[$i] -Workload $Workload -Location $Location
            }
        }
    }
    finally {
        Assert-PurviewConnectionNotDisconnected @guard
        if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
    }
    $results
}

function Test-PurviewRetentionPolicyUpdate {
    param($Record, [hashtable]$Parameters, [string[]]$LocationFields)

    if ($Parameters.ContainsKey('Enabled') -and
        -not [object]::Equals((ConvertFrom-PurviewBooleanValue $Record.Enabled), $Parameters.Enabled)) {
        return $false
    }
    if ($Parameters.ContainsKey('Comment') -and -not [object]::Equals($Record.Comment, $Parameters.Comment)) {
        return $false
    }

    foreach ($field in $LocationFields) {
        # A missing collection cannot prove removal. Only a detailed response
        # contains the configured bindings, even for a policy with locations.
        if ($Record.$field -isnot [Collections.IList]) { return $false }
        $observed = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($binding in $Record.$field) {
            if ($binding -is [string]) {
                $aliases = @($binding)
            } else {
                $aliases = @($binding.Name, $binding.ImmutableIdentity)
            }
            $valid = $false
            foreach ($alias in $aliases) {
                if ($null -eq $alias) { continue }
                $id = Get-PurviewComplianceIdentifier -Value $alias
                if (-not $id) { return $false }
                $null = $observed.Add($id)
                $valid = $true
            }
            if (-not $valid) { return $false }
        }
        foreach ($verb in 'Add', 'Remove') {
            foreach ($requested in $Parameters["$verb$field"]) {
                $id = Get-PurviewComplianceIdentifier -Value $requested
                if (-not $id -or $observed.Contains($id) -ne ($verb -eq 'Add')) { return $false }
            }
        }
    }
    return $true
}

function Invoke-PurviewComplianceAdminChange {
    param(
        [string]$CmdletName,

        [hashtable]$Parameters,

        [string]$RefererPath,

        [string]$ClientPage,

        [Alias('ExcludeServiceTypeHeader')]
        [switch]$UseExchangeAdmin,

        [switch]$Raw,

        [switch]$MailFlowAcknowledgement,

        [switch]$RequireValueArray,

        [hashtable]$ExpectedSettings,

        [switch]$ValidateDomainName,

        [string]$TenantId,

        [hashtable]$ConnectionGuard = (Get-PurviewComplianceConnectionGuard -TenantId $TenantId),

        [switch]$PassThru,

        [string]$ReadbackCmdlet,

        [switch]$ReadbackTransportConfig,

        [switch]$ReadbackAuditConfig,

        [object]$ReadbackGetter,

        [ValidateSet('Enabled', 'Disabled')]
        [string]$ExpectedReadbackState,

        [switch]$ReadbackRetentionPolicy,

        [switch]$ReadbackIdentityFromAcknowledgement,

        [string]$ReadbackIdentity,

        [string]$ReadbackIdentitySource,

        [string]$ReadbackInputName,

        [hashtable]$ReadbackAssignedGuids = @{},

        [object[]]$ReadbackPolicyIdentifiers,

        [string]$ExpectedPolicy,

        [switch]$PolicyOwnedRule,

        [switch]$RequireCanonicalName,

        [switch]$VerifyReadbackName,

        [switch]$AllowReadbackById,

        [switch]$RequirePolicyMatch,

        [switch]$ValidateWriteAcknowledgement,

        [switch]$RequireVerifiedAcknowledgement,

        [hashtable]$ExpectedAssignmentProperties = @{},

        [string[]]$ResourceIdProperty,

        [ValidateRange(0, 1500)]
        [int]$ReadbackRetryDelayMs = 1500,

        [string]$ExpectedFilePlanParent,

        [string]$ReadbackSearchName,

        [string]$ReadbackSearchAction
    )

    $expectedPolicyIdentifier = Get-PurviewComplianceIdentifier -Value $ExpectedPolicy
    if ($PSBoundParameters.ContainsKey('ExpectedPolicy') -and -not $expectedPolicyIdentifier) {
        throw 'Specify a valid parent policy name or assigned identity.'
    }
    if ([string]::IsNullOrWhiteSpace($TenantId) -and $ConnectionGuard.ContainsKey('ConnectionTenantId')) {
        $TenantId = $ConnectionGuard.ConnectionTenantId
    }
    $adminRequest = New-PurviewUccAdminRequest -RefererPath $RefererPath -ClientPage $ClientPage `
        -TenantId $TenantId -UseExchangeAdmin:$UseExchangeAdmin

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    try {
        $response = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $CmdletName -Parameters $Parameters `
            -PreserveJsonArray:($RequireVerifiedAcknowledgement -or $ReadbackAuditConfig)
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        throw
    }
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

    if (Test-PurviewComplianceAdminError -Response $response) {
        throw "Purview reported that $CmdletName failed."
    }
    if (-not ($PassThru -or $ValidateWriteAcknowledgement -or $RequireVerifiedAcknowledgement -or $ReadbackAuditConfig)) {
        if ($UseExchangeAdmin -or ('PolicyId' -in $ResourceIdProperty -and 'PolicyGuid' -in $ResourceIdProperty)) {
            $null = Get-PurviewComplianceAdminRecord -Response $response -IncludeEnvelope -ResourceIdProperty $ResourceIdProperty
        }
        return
    }

    $readbackFailure = "$CmdletName completed, but PassThru could not confirm a unique record."
    if (-not $PassThru) {
        $readbackFailure = "$CmdletName completed, but the write acknowledgement did not match the requested rule or policy."
    }
    $isCreate = $CmdletName.StartsWith('New-', [StringComparison]::OrdinalIgnoreCase)
    $stableFields = @(Get-PurviewComplianceStableIdentityField -ResourceIdProperty $ResourceIdProperty)
    $hasPolicyAliases = 'PolicyId' -in $ResourceIdProperty -and 'PolicyGuid' -in $ResourceIdProperty
    $comparisonFields = $stableFields
    if ($ReadbackTransportConfig) {
        $comparisonFields += 'Name'
        $transportConfigProperties = @('JournalingReportNdrTo', 'VoicemailJournalingEnabled')
    }
    if ($hasPolicyAliases) {
        $comparisonFields = $stableFields.Where({ $_ -ne 'PolicyGuid' })
    }
    $expectedIdentity = Get-PurviewComplianceIdentifier -Value $ReadbackIdentity
    $mayMatchResourceId = $AllowReadbackById
    $requireResourceIdMatch = $false
    if ($ReadbackAuditConfig) {
        $auditFields = @('UnifiedAuditLogIngestionEnabled', 'AdminAuditLogEnabled', 'AdminAuditLogAgeLimit')
        $auditIdentityFields = $stableFields + @(Get-PurviewComplianceRecordDisplayField)
        $auditEnvelopeFields = $auditIdentityFields + @(Get-PurviewComplianceRecordOwnershipField)
        $auditRecords = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $auditFields -AdditionalEnvelopeIdentityProperties $auditEnvelopeFields)
        if ($auditRecords.Count -ne 1 -or -not (Test-PurviewAuditConfigRecord -Record $auditRecords[0] -Parameters $Parameters -Acknowledgement)) {
            throw "$CmdletName completed, but the write acknowledgement did not confirm the audit log configuration."
        }
        $auditIdentifiers = @{}
        foreach ($field in $auditIdentityFields) {
            if ($null -ne $auditRecords[0].$field) {
                $identifier = Get-PurviewComplianceIdentifier -Value $auditRecords[0].$field
                if (-not $identifier) {
                    throw 'The audit log configuration contains an invalid identity.'
                }
                $auditIdentifiers[$field] = $identifier
            }
        }
        if (-not $PassThru) {
            return
        }
    }
    $organizationConfig = $CmdletName -eq 'Set-OrganizationConfig'
    if ($organizationConfig) {
        $configIds = $stableFields + @(Get-PurviewComplianceRecordDisplayField) + @('OrganizationId', 'OrganizationGuid')
        $configFields = @((Get-PurviewOrganizationConfigField) | Where-Object { $_ -notin $configIds }) + @($ExpectedSettings.psbase.Keys)
        $configRecords = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $configFields -RequireValueArray `
                -AdditionalEnvelopeIdentityProperties ($configIds + @(Get-PurviewComplianceRecordOwnershipField)))
        if ($configRecords.Count -ne 1 -or
            -not (Test-PurviewAdminSettingEvidence -Record $configRecords[0] -Settings $ExpectedSettings -Acknowledgement)) {
            throw "$CmdletName completed, but the write acknowledgement did not confirm the organization configuration."
        }
        Assert-PurviewSingletonConfig -Record $configRecords[0]
        if (-not $PassThru) {
            if ($Raw) { return ,$response }
            return
        }
    }
    $verifiedTarget = if ($RequireVerifiedAcknowledgement -and -not $organizationConfig) {
        $recordFields = $stableFields + @(Get-PurviewComplianceRecordDisplayField)
        $ownershipFields = @(Get-PurviewComplianceRecordOwnershipField)
        if ($ValidateDomainName) { $ownershipFields += 'DomainName' }
        $target = @{
            StableFields         = $stableFields
            ExpectedIdentity     = $expectedIdentity
            IdentityIsDisplayName = $MailFlowAcknowledgement
            ExpectedFallbackField = if ('RulePackageId' -in $ResourceIdProperty -and $ReadbackIdentitySource -in 'Identity', 'RuleCollectionName' -and
                -not $ReadbackAssignedGuids.psbase.Count) { $ReadbackIdentitySource }
            ExpectedName         = if (($MailFlowAcknowledgement -or $null -ne $ExpectedSettings) -and $Parameters.ContainsKey('Name')) { $Parameters.Name }
                                   elseif ($RequireCanonicalName) { $ReadbackIdentity } else { $ReadbackInputName }
            ExpectedIdentifiers  = $ReadbackAssignedGuids.Clone()
            ExpectedDomainName   = if ($ValidateDomainName -and $isCreate) { $Parameters.DomainName }
            RequireCanonicalName = $RequireCanonicalName
            RequireAssignedIdentity = $CmdletName -eq 'Set-ManagementRoleAssignment'
        }
        if ($null -ne $ExpectedSettings) {
            $ownershipFields += @($ExpectedSettings.psbase.Keys)
        }
        $acknowledgement = @(Resolve-PurviewRecordCollection -Response $response -RecordProperties $recordFields -AdditionalEnvelopeIdentityProperties $ownershipFields -RequireValueArray:($MailFlowAcknowledgement -or $RequireValueArray))
        foreach ($record in $acknowledgement) {
            Assert-PurviewComplianceRecordDisplayField -Record $record -ValidateDomainName:$ValidateDomainName
            if ('UserPrincipalName' -in $ResourceIdProperty) {
                Assert-PurviewCaseAdminPrincipal -Record $record
            }
        }
        if ($ReadbackIdentityFromAcknowledgement -and $acknowledgement.Count -eq 1) {
            $record = $acknowledgement[0]
            $assigned = Get-PurviewComplianceAssignedRuleIdentifier -Record $record -StableFields $stableFields
            if (-not $assigned.psbase.Count) {
                # Match a fallback on its original field when FileData returns no assigned identifier.
                foreach ($field in 'Identity', 'RuleCollectionName', 'Name') {
                    $identifier = Get-PurviewComplianceIdentifier -Value $record.$field
                    if ($identifier) {
                        $target.ExpectedIdentity = $identifier
                        if ($field -ne 'Name') {
                            $target.ExpectedFallbackField = $field
                        }
                        break
                    }
                }
            }
        }
        # Exchange may acknowledge a write with an empty result array. Validate any returned record even without PassThru.
        $emptyResult = $MailFlowAcknowledgement -and $acknowledgement.Count -eq 0 -and (
            $response -is [System.Collections.IList] -or $response.value -is [System.Collections.IList] -or
            $response.ResultData -is [System.Collections.IList])
        if (-not $emptyResult -and ($acknowledgement.Count -ne 1 -or
            ($CmdletName -like '*-ManagementRoleAssignment' -and -not (Test-PurviewAssignmentPrincipal -Record $acknowledgement[0])) -or
            ($null -ne $ExpectedSettings -and -not (Test-PurviewAdminSettingEvidence -Record $acknowledgement[0] -Settings $ExpectedSettings -Acknowledgement)) -or
            -not (Test-PurviewComplianceChangeTarget -Record $acknowledgement[0] @target -AllowNameOnly) -or
            -not (Test-PurviewComplianceAssignmentEvidence -Record $acknowledgement[0] -ExpectedProperties $ExpectedAssignmentProperties))) {
            throw "$CmdletName completed, but the write acknowledgement did not match the requested target."
        }
        if (-not $PassThru) {
            if ($Raw) {
                return ,$response
            }
            return
        }
        if (-not $emptyResult) {
            $assigned = Get-PurviewComplianceAssignedRuleIdentifier -Record $acknowledgement[0] -StableFields $stableFields -IdentityIsDisplayName:$MailFlowAcknowledgement
            foreach ($field in $assigned.psbase.Keys) {
                $target.ExpectedIdentifiers[$field] = $assigned[$field]
            }
            if ([string]::IsNullOrWhiteSpace($target.ExpectedName)) {
                $target.ExpectedName = $acknowledgement[0].Name
            }
        }
        $target
    }
    $writeRecords = if (-not ($RequireVerifiedAcknowledgement -or $ReadbackAuditConfig)) {
        @(Get-PurviewComplianceAdminRecord -Response $response -IncludeEnvelope -ResourceIdProperty $ResourceIdProperty)
    }
    $verifyRuleTarget = $ValidateWriteAcknowledgement -and -not $isCreate -and -not $RequireCanonicalName
    $requireAssignedRuleTarget = $verifyRuleTarget -and (
        (Get-PurviewComplianceAssignedGuid -Value $expectedIdentity) -or
        ($ReadbackIdentitySource -in $stableFields -and $ReadbackIdentitySource -ne 'Identity'))
    if ($ValidateWriteAcknowledgement) {
        foreach ($record in $writeRecords) {
            $assigned = Get-PurviewComplianceAssignedRuleIdentifier -Record $record -StableFields $stableFields
            if (-not (Test-PurviewComplianceRulePolicy -Rule $record)) {
                throw $readbackFailure
            }
            if (-not $verifyRuleTarget) {
                continue
            }
            if ($expectedIdentity -in $assigned.psbase.Values) {
                $requireAssignedRuleTarget = $true
                continue
            }
            $hasDisplayIdentity = $record.Identity -or $record.Name -or $record.DisplayName
            if (-not ($assigned.psbase.Count -or $hasDisplayIdentity)) {
                continue
            }
            if ($requireAssignedRuleTarget) {
                # A name-only acknowledgement can corroborate a pipeline record's name.
                if ($assigned.psbase.Count -or -not $ReadbackIdentitySource -or -not $ReadbackInputName -or
                    -not (Test-PurviewComplianceRuleDisplayIdentity -Record $record -Identity $ReadbackInputName)) {
                    throw $readbackFailure
                }
            }
            elseif (-not (Test-PurviewComplianceRuleDisplayIdentity -Record $record -Identity $expectedIdentity -HasAssignedIdentity:($assigned.psbase.Count -gt 0))) {
                throw $readbackFailure
            }
        }
    }
    $inputName = if ($PolicyOwnedRule) { $ReadbackAssignedGuids['Name'] }
    if ($VerifyReadbackName) {
        $inputName = if ($isCreate) { $Parameters['Name'] } else { $ReadbackInputName }
        foreach ($record in $writeRecords) {
            if ($record.Name -isnot [string] -or [string]::IsNullOrWhiteSpace($record.Name)) {
                continue
            }
            if (-not [string]::IsNullOrWhiteSpace($inputName) -and
                -not [string]::Equals($inputName, $record.Name, [StringComparison]::OrdinalIgnoreCase)) {
                if (-not ($mayMatchResourceId -and (Test-PurviewComplianceRecordIdentity -Record $record -Identity $expectedIdentity -StableFields $stableFields))) {
                    throw $readbackFailure
                }
                $requireResourceIdMatch = $true
            }
            $inputName = $record.Name
            $mayMatchResourceId = $false
        }
    }
    $filePlanParentIdentifiers = @(Get-PurviewComplianceIdentifier -Value $ExpectedFilePlanParent)
    foreach ($record in $writeRecords) {
        if ($isCreate -and ($RequireCanonicalName -or $ReadbackSearchAction) -and $null -ne $record.Name -and
            ($record.Name -isnot [string] -or (-not [string]::IsNullOrWhiteSpace($record.Name) -and
                -not [string]::Equals($record.Name, $ReadbackIdentity, [StringComparison]::OrdinalIgnoreCase)))) {
            throw $readbackFailure
        }
        if ($ReadbackSearchAction -and -not (Test-PurviewComplianceSearchActionEvidence -Record $record -SearchName $ReadbackSearchName -Action $ReadbackSearchAction)) {
            throw $readbackFailure
        }
        if ($ExpectedFilePlanParent) {
            $writeParent = Get-PurviewComplianceFilePlanParentEvidence -Record $record -ExpectedIdentifiers $filePlanParentIdentifiers
            if (-not $writeParent) {
                throw $readbackFailure
            }
            $filePlanParentIdentifiers = @($filePlanParentIdentifiers + $writeParent.Identifiers | Select-Object -Unique)
        }
    }
    $writeIdentifiers = @{}
    foreach ($field in $comparisonFields) {
        $identifiers = @(
            foreach ($record in $writeRecords) {
                if ($field -eq 'Identity' -and -not $ReadbackSearchAction -and -not $ReadbackTransportConfig) {
                    Get-PurviewComplianceAssignedGuid -Value $record.$field
                }
                elseif ($hasPolicyAliases -and $field -eq 'PolicyId') {
                    Get-PurviewCompliancePolicyId -Record $record
                }
                else {
                    Get-PurviewComplianceIdentifier -Value $record.$field
                }
            }
        ) | Select-Object -Unique
        if (@($identifiers).Count -gt 1) {
            throw $readbackFailure
        }
        if ($identifiers) {
            $writeIdentifiers[$field] = $identifiers
        }
    }

    foreach ($field in $ReadbackAssignedGuids.psbase.Keys) {
        if ($PolicyOwnedRule -and $field -notin $stableFields) {
            continue
        }
        $comparisonField = if ($hasPolicyAliases -and $field -eq 'PolicyGuid') { 'PolicyId' } else { $field }
        if ($writeIdentifiers.ContainsKey($comparisonField) -and $writeIdentifiers[$comparisonField] -ne $ReadbackAssignedGuids[$field]) {
            throw $readbackFailure
        }
        $writeIdentifiers[$comparisonField] = $ReadbackAssignedGuids[$field]
    }

    $targetGuid = if (-not $RequireCanonicalName) {
        Get-PurviewComplianceAssignedGuid -Value $Parameters['Identity']
    }
    $requireTargetMatch = -not $targetGuid -and (($UseExchangeAdmin -and $AllowReadbackById) -or $CmdletName -eq 'Set-ComplianceTag')
    $guidSource = if ($ReadbackIdentitySource -in $stableFields) { $ReadbackIdentitySource }
    if ($hasPolicyAliases -and $guidSource -eq 'PolicyGuid') {
        $guidSource = 'PolicyId'
    }
    if ($targetGuid -and $guidSource) {
        $writeSourceGuid = Get-PurviewComplianceAssignedGuid -Value $writeIdentifiers[$guidSource]
        if ($writeSourceGuid -and $writeSourceGuid -ne $targetGuid) {
            throw $readbackFailure
        }
        $writeIdentifiers[$guidSource] = $targetGuid
    }
    $requiredGuids = @(
        if ($targetGuid) { $targetGuid }
        foreach ($field in $stableFields) {
            Get-PurviewComplianceAssignedGuid -Value $writeIdentifiers[$field]
        }
    ) | Select-Object -Unique

    $readbackParameters = @{ Identity = $ReadbackIdentity }
    if ($ReadbackRetentionPolicy) {
        $locationFields = @('ExchangeLocation', 'SharePointLocation', 'OneDriveLocation').Where({
            $Parameters.ContainsKey("Add$_") -or $Parameters.ContainsKey("Remove$_")
        })
        if ($locationFields.Count) { $readbackParameters.DistributionDetail = $true }
    }
    $policyIdentifiers = if ($PolicyOwnedRule) {
        @(
            foreach ($identifier in $ReadbackPolicyIdentifiers) {
                $identifier
            }
            foreach ($record in $writeRecords) {
                Get-PurviewCompliancePolicyIdentifier -Record $record
            }
        )
    }
    if ($PolicyOwnedRule -and -not (Test-PurviewComplianceRulePolicy -ExpectedIdentifiers $policyIdentifiers -RequestedPolicy $expectedPolicyIdentifier)) {
        throw $readbackFailure
    }
    if (-not $PassThru) {
        return
    }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        if ($attempt -gt 1 -and $ReadbackRetryDelayMs -gt 0) {
            Start-Sleep -Milliseconds $ReadbackRetryDelayMs
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        }

        try {
            if ($ReadbackSearchAction) {
                $readback = & $ReadbackGetter -SearchName $ReadbackSearchName -Action $ReadbackSearchAction -TenantId $TenantId -ErrorAction Stop
            }
            elseif ($ReadbackGetter -and $RequirePolicyMatch -and $ExpectedPolicy) {
                $readback = & $ReadbackGetter -Policy $ExpectedPolicy -TenantId $TenantId -ErrorAction Stop
            }
            elseif ($ReadbackGetter -is [scriptblock]) {
                $readback = & $ReadbackGetter $adminRequest
            }
            elseif ($ReadbackGetter) {
                $readback = & $ReadbackGetter -TenantId $TenantId -Raw:(-not $RequireVerifiedAcknowledgement) -ErrorAction Stop
            }
            elseif ($ReadbackTransportConfig -or $ReadbackAuditConfig) {
                $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $ReadbackCmdlet -PreserveJsonArray
            }
            else {
                $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $ReadbackCmdlet -Parameters $readbackParameters -PreserveJsonArray
            }
            $readbackRejected = Test-PurviewComplianceAdminError -Response $readback
            if ($ReadbackTransportConfig -and -not $readbackRejected) {
                $transportRecords = @(
                    Resolve-PurviewRecordCollection -Response $readback -RecordProperties $transportConfigProperties `
                        -AdditionalEnvelopeIdentityProperties $comparisonFields
                )
            }
            if ($ReadbackAuditConfig -and -not $readbackRejected) {
                $auditRecords = @(Resolve-PurviewRecordCollection -Response $readback -RecordProperties $auditFields -AdditionalEnvelopeIdentityProperties $auditEnvelopeFields)
            }
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            if (($_.FullyQualifiedErrorId -split ',', 2)[0] -eq 'PurviewAdminReadTransient') {
                continue
            }
            throw $readbackFailure
        }
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        if ($readbackRejected) {
            throw $readbackFailure
        }

        if ($organizationConfig) {
            if ($null -eq $readback) { continue }
            $records = @($readback)
            if ($records.Count -ne 1 -or -not (Test-PurviewAdminSettingEvidence -Record $records[0] -Settings $ExpectedSettings)) {
                throw $readbackFailure
            }
            foreach ($field in $configIds) {
                if ($null -ne $configRecords[0].$field -and $null -ne $records[0].$field -and
                    (Get-PurviewComplianceIdentifier -Value $configRecords[0].$field) -ne (Get-PurviewComplianceIdentifier -Value $records[0].$field)) {
                    throw $readbackFailure
                }
            }
            return $records[0]
        }

        if ($ReadbackTransportConfig) {
            if ($transportRecords.Count -eq 0) {
                continue
            }
            if ($transportRecords.Count -ne 1 -or
                -not (Test-PurviewTransportConfigReadback -Record $transportRecords[0] -Parameters $Parameters -WriteIdentifiers $writeIdentifiers)) {
                throw $readbackFailure
            }
            return $transportRecords[0]
        }

        if ($ReadbackAuditConfig) {
            if ($auditRecords.Count -eq 0) {
                continue
            }
            if ($auditRecords.Count -ne 1 -or
                -not (Test-PurviewAuditConfigRecord -Record $auditRecords[0] -Parameters $Parameters -WriteIdentifiers $auditIdentifiers)) {
                throw $readbackFailure
            }
            foreach ($field in $auditIdentityFields) {
                if ($null -ne $auditRecords[0].$field -and -not (Get-PurviewComplianceIdentifier -Value $auditRecords[0].$field)) {
                    throw $readbackFailure
                }
            }
            return $auditRecords[0]
        }

        $readbackRecords = if ($RequireVerifiedAcknowledgement) {
            $readback
        }
        else {
            Get-PurviewComplianceAdminRecord -Response $readback -ResourceIdProperty $ResourceIdProperty
        }
        $verifiedRecords = @(
            :candidate foreach ($record in $readbackRecords) {
                if ($RequireVerifiedAcknowledgement) {
                    if ($MailFlowAcknowledgement -and $Parameters.ContainsKey('Name') -and $record.Name -ne $Parameters.Name) {
                        continue
                    }
                    if ((Test-PurviewComplianceChangeTarget -Record $record @verifiedTarget) -and
                        ($null -eq $ExpectedSettings -or (Test-PurviewAdminSettingEvidence -Record $record -Settings $ExpectedSettings)) -and
                        (Test-PurviewComplianceAssignmentEvidence -Record $record -ExpectedProperties $ExpectedAssignmentProperties)) {
                        $record
                    }
                    continue
                }
                if ($verifyRuleTarget) {
                    $assigned = Get-PurviewComplianceAssignedRuleIdentifier -Record $record -StableFields $stableFields
                    if ($expectedIdentity -notin $assigned.psbase.Values -and ($requireAssignedRuleTarget -or
                            -not (Test-PurviewComplianceRuleDisplayIdentity -Record $record -Identity $expectedIdentity -HasAssignedIdentity:($assigned.psbase.Count -gt 0)))) {
                        continue
                    }
                }
                if ($RequireCanonicalName -and ($record.Name -isnot [string] -or
                        -not [string]::Equals($record.Name, $ReadbackIdentity, [StringComparison]::OrdinalIgnoreCase))) {
                    continue
                }
                if ($ReadbackSearchAction -and (
                        -not (Test-PurviewComplianceSearchActionEvidence -Record $record -SearchName $ReadbackSearchName -Action $ReadbackSearchAction) -or
                        ($null -ne $record.Name -and ($record.Name -isnot [string] -or
                            -not [string]::Equals($record.Name, $ReadbackIdentity, [StringComparison]::OrdinalIgnoreCase))))) {
                    continue
                }
                if ($ExpectedFilePlanParent -and
                    -not (Get-PurviewComplianceFilePlanParentEvidence -Record $record -ExpectedIdentifiers $filePlanParentIdentifiers)) {
                    continue
                }
                if ($requireTargetMatch -and
                    -not ($record.Name -is [string] -and [string]::Equals($record.Name, $expectedIdentity, [StringComparison]::OrdinalIgnoreCase)) -and
                    -not (Test-PurviewComplianceRecordIdentity -Record $record -Identity $expectedIdentity -StableFields $stableFields)) {
                    continue
                }
                $matchesResourceId = ($mayMatchResourceId -or $requireResourceIdMatch) -and
                    (Test-PurviewComplianceRecordIdentity -Record $record -Identity $expectedIdentity -StableFields $stableFields)
                if ($requireResourceIdMatch -and -not $matchesResourceId) {
                    continue
                }
                if (-not [string]::IsNullOrWhiteSpace($inputName) -and
                    $record.Name -is [string] -and -not [string]::IsNullOrWhiteSpace($record.Name) -and
                    -not [string]::Equals($inputName, $record.Name, [StringComparison]::OrdinalIgnoreCase) -and
                    -not ($mayMatchResourceId -and $matchesResourceId)) {
                    continue
                }
                if (($PolicyOwnedRule -or ($UseExchangeAdmin -and 'RuleId' -in $ResourceIdProperty)) -and $ReadbackIdentitySource -in 'Identity', 'RuleId') {
                    $actualSourceIdentity = Get-PurviewComplianceIdentifier -Value $record.$ReadbackIdentitySource
                    if ($actualSourceIdentity -and -not [string]::Equals($actualSourceIdentity, $expectedIdentity, [StringComparison]::OrdinalIgnoreCase)) {
                        continue
                    }
                }
                if ($PolicyOwnedRule -and
                    -not (Test-PurviewComplianceRulePolicy -Rule $record -ExpectedIdentifiers $policyIdentifiers -RequestedPolicy $expectedPolicyIdentifier -RequireMatch:($RequirePolicyMatch -and ($policyIdentifiers -or $expectedPolicyIdentifier)))) {
                    continue
                }

                # Compare secondary identifiers by field with the input and write response.
                $matchedIdentifier = $false
                foreach ($field in $writeIdentifiers.psbase.Keys) {
                    $actualId = if ($field -eq 'Identity' -and -not $ReadbackSearchAction) {
                        Get-PurviewComplianceAssignedGuid -Value $record.$field
                    }
                    elseif ($hasPolicyAliases -and $field -eq 'PolicyId') {
                        Get-PurviewCompliancePolicyId -Record $record
                    }
                    else {
                        Get-PurviewComplianceIdentifier -Value $record.$field
                    }
                    if (-not $actualId) {
                        if ($ReadbackSearchAction -and $field -eq 'Identity' -and $record.Name -eq $writeIdentifiers[$field]) {
                            $matchedIdentifier = $true
                        }
                        continue
                    }
                    if (-not [string]::Equals($actualId, $writeIdentifiers[$field], [StringComparison]::OrdinalIgnoreCase)) {
                        continue candidate
                    }
                    $matchedIdentifier = $true
                }

                if ($requiredGuids) {
                    # A getter can report an assigned GUID in a different stable field.
                    $actualGuids = foreach ($field in $stableFields) {
                        Get-PurviewComplianceAssignedGuid -Value $record.$field
                    }
                    foreach ($assignedGuid in $requiredGuids) {
                        if ($assignedGuid -notin $actualGuids) {
                            continue candidate
                        }
                    }
                    $record
                    continue
                }

                if ($writeIdentifiers.psbase.Count -and (-not $isCreate -or $ReadbackSearchAction)) {
                    if ($matchedIdentifier) {
                        $record
                    }
                    continue
                }

                if ($isCreate) {
                    if ((-not $writeIdentifiers.psbase.Count -or $matchedIdentifier) -and $record.Name -is [string] -and
                        [string]::Equals($record.Name, $ReadbackIdentity, [StringComparison]::OrdinalIgnoreCase)) {
                        $record
                    }
                    continue
                }

                foreach ($field in ($stableFields + @('Name', 'DisplayName'))) {
                    $actualId = Get-PurviewComplianceIdentifier -Value $record.$field
                    if ($actualId -and [string]::Equals($actualId, $expectedIdentity, [StringComparison]::OrdinalIgnoreCase)) {
                        $record
                        break
                    }
                }
            }
        )
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        if ($verifiedRecords.Count -gt 1) {
            throw $readbackFailure
        }
        if ($verifiedRecords.Count -eq 1) {
            if ($ExpectedReadbackState -and ($verifiedRecords[0].State -isnot [string] -or
                    $verifiedRecords[0].State -ne $ExpectedReadbackState)) {
                continue
            }
            if ($ReadbackRetentionPolicy -and -not (Test-PurviewRetentionPolicyUpdate -Record $verifiedRecords[0] -Parameters $Parameters -LocationFields $locationFields)) {
                continue
            }
            return $verifiedRecords[0]
        }
    }

    throw $readbackFailure
}
