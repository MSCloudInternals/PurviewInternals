function Resolve-PurviewDlpMutationTarget {
    param([object]$InputObject, [string]$ResourceField)

    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [System.Collections.IDictionary]) {
        throw 'Supply a single DLP record or response envelope. Pipe records individually to process a collection.'
    }

    $stableFields = @($ResourceField, 'Guid', 'ImmutableId', 'ExchangeObjectId')
    $identityProperties = $stableFields + @('Identity', 'Name', 'DisplayName')
    $properties = if ($InputObject -is [System.Collections.IDictionary]) { $InputObject.Keys } else { $InputObject.PSObject.Properties.Name }
    $envelopeProperties = @('ResultData', 'value') | Where-Object { $_ -in $properties }
    if (@($envelopeProperties).Count -gt 1 -or
        ($envelopeProperties -and ($identityProperties | Where-Object { $_ -in $properties }))) {
        throw 'Ambiguous DLP input. Supply a record with identity properties or an envelope containing records.'
    }

    if (Test-PurviewComplianceAdminError -Response $InputObject) {
        throw 'Cannot use a failed DLP response as a mutation target.'
    }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $records = if ($envelopeProperties) {
        $collection = $InputObject.$envelopeProperties
        if ($null -ne $collection -and $collection -isnot [System.Collections.IList]) {
            throw 'A DLP response envelope must contain a collection of records.'
        }
        $collection
    }
    else {
        $InputObject
    }
    foreach ($record in $records) {
        if ($record -is [System.Collections.IEnumerable] -and $record -isnot [System.Collections.IDictionary]) {
            throw 'A DLP response envelope must contain individual records.'
        }
        if ($envelopeProperties) {
            $recordProperties = if ($record -is [System.Collections.IDictionary]) { $record.Keys } else { $record.PSObject.Properties.Name }
            if ('ResultData' -in $recordProperties -or 'value' -in $recordProperties) {
                throw 'A DLP response envelope must contain records, not nested envelopes.'
            }
        }
        $recordIdentity = $null
        $aliases = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $identityProperties) {
            $value = $record.$property
            if ($null -ne $value -and $value -isnot [string] -and $value -isnot [guid]) {
                throw 'A DLP mutation target must have a scalar identity.'
            }
            if (-not (Test-PurviewDlpAssignedIdentifier -Value $value)) { continue }
            $guid = Get-PurviewComplianceAssignedGuid -Value $value
            if (-not $recordIdentity -or $property -in $stableFields -or ($property -eq 'Identity' -and $guid)) {
                $null = $aliases.Add(($guid ?? [string]$value))
            }
            $recordIdentity ??= [string]$value
        }
        if (-not $recordIdentity) {
            throw 'The DLP input contains a record without an identity.'
        }
        if ($seen.Overlaps($aliases)) {
            throw 'A DLP response contains duplicate mutation targets.'
        }
        $seen.UnionWith($aliases)
        @{ Identity = $recordIdentity; Record = $record }
    }
}

function Invoke-PurviewDlpComplianceChange {
    param(
        [string]$CmdletName,

        [hashtable]$Parameters,

        [string]$TenantId,

        [hashtable]$ConnectionGuard,

        [switch]$PassThru,

        [string]$ReadbackIdentity,

        [string]$ReadbackPolicy,

        [object]$InputRecord,

        [ValidateRange(1, 3)]
        [int]$ReadbackMaxAttempts = 3,

        [ValidateRange(0, 1500)]
        [int]$ReadbackRetryDelayMilliseconds = 1500
    )

    $adminRequest = Get-PurviewDlpAdminRequest -TenantId $TenantId

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    $response = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $CmdletName -Parameters $Parameters
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

    if ((Get-PurviewAdminApiErrorMessage -Response $response) -or (Test-PurviewComplianceAdminError -Response $response)) {
        # Service error details can include request data.
        throw "Purview reported that $CmdletName failed."
    }

    if ($PassThru) {
        $readbackParameters = if ($ReadbackPolicy) {
            @{ Policy = $ReadbackPolicy }
        }
        else {
            @{ Identity = $ReadbackIdentity }
        }
        $readbackFailure = "$CmdletName completed, but PassThru could not confirm a unique record."
        $readbackCmdlet = $CmdletName -replace '^[^-]+-', 'Get-'

        $isRule = $readbackCmdlet -eq 'Get-DlpComplianceRule'
        $idProperty = if ($isRule) { 'RuleId' } else { 'PolicyId' }
        $stableProperties = @($idProperty, 'Guid', 'ImmutableId', 'ExchangeObjectId')
        $writeRecords = @($response) + @($response.value)
        if ($null -ne $InputRecord) {
            $writeRecords += $InputRecord
        }
        $writeIdentifiers = @{}
        foreach ($property in $stableProperties) {
            $identifiers = @(
                foreach ($writeRecord in $writeRecords) {
                    if (Test-PurviewDlpAssignedIdentifier -Value $writeRecord.$property) {
                        [string]$writeRecord.$property
                    }
                }
            )
            if ($identifiers.Count) {
                $writeIdentifiers[$property] = $identifiers
            }
        }

        for ($attempt = 1; $attempt -le $ReadbackMaxAttempts; $attempt++) {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            if ($attempt -gt 1 -and $ReadbackRetryDelayMilliseconds -gt 0) {
                Start-Sleep -Milliseconds $ReadbackRetryDelayMilliseconds
                Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
            }

            try {
                $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $readbackCmdlet -Parameters $readbackParameters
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

            if ((Get-PurviewAdminApiErrorMessage -Response $readback) -or (Test-PurviewComplianceAdminError -Response $readback)) {
                throw $readbackFailure
            }

            $stableRecords = [Collections.Generic.List[object]]::new()
            $identityRecords = @(
                foreach ($record in $readback.value) {
                    if ($isRule -and $null -ne $InputRecord -and -not (Test-PurviewDlpInputRulePolicy -Rule $record -InputRule $InputRecord)) {
                        continue
                    }
                    if ($isRule -and -not (Test-PurviewDlpRulePolicy -Rule $record -Policy $ReadbackPolicy -WriteRecords $writeRecords)) {
                        continue
                    }

                    $stableMatch = $null
                    foreach ($property in $writeIdentifiers.Keys) {
                        $actual = [string]$record.$property
                        if (-not (Test-PurviewDlpAssignedIdentifier -Value $actual)) {
                            # Never fall back to a name when an input ID is missing.
                            if ($null -ne $InputRecord -and (Test-PurviewDlpAssignedIdentifier -Value $InputRecord.$property)) {
                                $stableMatch = $false
                                break
                            }
                            continue
                        }
                        $differences = $writeIdentifiers[$property] | Where-Object {
                            -not [string]::Equals($_, $actual, [StringComparison]::OrdinalIgnoreCase)
                        }
                        $stableMatch = -not $differences
                        if (-not $stableMatch) {
                            break
                        }
                    }
                    if ($stableMatch) {
                        $stableRecords.Add($record)
                    }
                    elseif ($null -eq $stableMatch) {
                        $identityValues = @($record.Name)
                        if ($CmdletName -like 'Set-*') {
                            $identityValues += @($record.$idProperty, $record.Guid, $record.ImmutableId,
                                $record.ExchangeObjectId, $record.Id, $record.Identity)
                        }
                        if (Test-PurviewDlpIdentifier -Values $identityValues -Target $ReadbackIdentity) {
                            $record
                        }
                    }
                }
            )
            $verifiedRecords = if ($stableRecords.Count) { ,$stableRecords } else { ,$identityRecords }
            if ($verifiedRecords.Count -gt 1) {
                throw $readbackFailure
            }
            if ($verifiedRecords.Count -eq 1) {
                return $verifiedRecords[0]
            }
        }
        throw $readbackFailure
    }
}

function Get-PurviewDlpCommandParameter {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters
    )

    $localParameters = @('AdditionalParameters', 'TenantId', 'PassThru') +
        [System.Management.Automation.PSCmdlet]::CommonParameters +
        [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
    $parameters = @{}
    foreach ($key in $BoundParameters.Keys) {
        if ($key -notin $localParameters) {
            $parameters[$key] = $BoundParameters[$key]
        }
    }

    if ($parameters.ContainsKey('AdvancedRule')) {
        $rule = $parameters.AdvancedRule
        $baseValue = $rule
        if ($null -ne $rule) {
            $baseValue = $rule.PSObject.BaseObject
        }
        if ($baseValue -is [string] -or $null -eq $rule) {
            if ([string]::IsNullOrWhiteSpace($baseValue)) {
                throw 'AdvancedRule requires nonempty JSON.'
            }
            try {
                $document = [System.Text.Json.JsonDocument]::Parse([string]$baseValue)
                $document.Dispose()
            }
            catch {
                Remove-PurviewRequestErrorRecord -Record $_
                throw 'AdvancedRule contains invalid JSON.'
            }
            $parameters.AdvancedRule = $baseValue
        }
        elseif ($rule -is [System.Collections.IDictionary] -or $rule -is [pscustomobject] -or $rule -is [array]) {
            $parameters.AdvancedRule = ConvertTo-PurviewRequestJson -InputObject $rule -Depth 20 -Description 'AdvancedRule'
        }
        else {
            throw 'AdvancedRule requires JSON text, an object, or an array.'
        }
    }

    $reservedNames = @('Identity') + @($Command.Parameters.Keys) + @($Command.Parameters.Values.Aliases)
    $additionalParameters = $BoundParameters['AdditionalParameters'] ?? @{}
    foreach ($entry in $additionalParameters.GetEnumerator()) {
        if ($entry.Key -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.Key) -or $entry.Key -ne $entry.Key.Trim()) {
            throw 'AdditionalParameters keys must be nonblank parameter names without surrounding whitespace.'
        }
        if ($entry.Key -in $reservedNames -or $parameters.ContainsKey($entry.Key)) {
            throw 'AdditionalParameters contains a duplicate or reserved parameter name. Use the typed parameters when available.'
        }

        $parameters[$entry.Key] = $entry.Value
    }

    return $parameters
}

function Test-PurviewDlpInputRulePolicy {
    param([object]$Rule, [object]$InputRule)

    # Policy can hold either a GUID or a name. Compare like fields across aliases.
    $idFields = @('PolicyId', 'PolicyGuid', 'ParentPolicyId')
    $nameFields = @('PolicyName', 'ParentPolicyName')
    $guid = [guid]::Empty
    $matchedId = $false
    foreach ($field in $idFields + 'Policy' + $nameFields) {
        $expected = [string]$InputRule.$field
        if (-not (Test-PurviewDlpAssignedIdentifier -Value $expected)) {
            continue
        }
        $isId = $field -in $idFields -or ($field -eq 'Policy' -and [guid]::TryParse($expected, [ref]$guid))
        $aliases = if ($isId) { $idFields } else { $nameFields }
        if ($isId -eq [guid]::TryParse([string]$Rule.Policy, [ref]$guid)) {
            $aliases += 'Policy'
        }
        $found = $false
        foreach ($alias in $aliases) {
            if (Test-PurviewDlpAssignedIdentifier -Value $Rule.$alias) {
                if (-not [string]::Equals($expected, $Rule.$alias, [StringComparison]::OrdinalIgnoreCase)) {
                    return $false
                }
                $found = $true
            }
        }
        # A confirmed ID is sufficient if the service omitted the name.
        # Conflicting aliases still fail, and names cannot stand in for an ID.
        if ($isId) {
            if (-not $found) { return $false }
            $matchedId = $true
        }
        elseif (-not $found -and -not $matchedId) { return $false }
    }
    return $true
}

function Test-PurviewDlpRulePolicy {
    param(
        [object]$Rule,

        [string]$Policy,

        [object[]]$WriteRecords
    )

    if (-not (Test-PurviewDlpAssignedIdentifier -Value $Policy)) {
        $Policy = ''
    }

    $guid = [guid]::Empty
    $targetIsId = [guid]::TryParse($Policy, [ref]$guid)
    $comparableField = $false
    $targetMatches = $false
    foreach ($property in 'Policy', 'PolicyId', 'PolicyGuid', 'PolicyName', 'ParentPolicyId', 'ParentPolicyName') {
        $value = [string]$Rule.$property
        if (-not (Test-PurviewDlpAssignedIdentifier -Value $value)) {
            continue
        }
        $valueIsId = [guid]::TryParse($value, [ref]$guid)
        foreach ($writeRecord in $WriteRecords) {
            $writtenValue = [string]$writeRecord.$property
            if (-not (Test-PurviewDlpAssignedIdentifier -Value $writtenValue)) {
                continue
            }
            if ($property -eq 'Policy' -and $valueIsId -ne [guid]::TryParse($writtenValue, [ref]$guid)) {
                continue
            }
            if (-not [string]::Equals($value, $writtenValue, [StringComparison]::OrdinalIgnoreCase)) {
                return $false
            }
        }

        if (-not $Policy) {
            continue
        }
        if ([string]::Equals($value, $Policy, [StringComparison]::OrdinalIgnoreCase)) {
            $targetMatches = $true
        }

        # A policy GUID and a policy name cannot corroborate each other.
        if ($targetIsId -eq $valueIsId -or ($targetIsId -and $property -in 'PolicyId', 'PolicyGuid', 'ParentPolicyId')) {
            $comparableField = $true
        }
    }
    return $targetMatches -or -not $comparableField
}

function Test-PurviewDlpIdentifier {
    param(
        [object[]]$Values,

        [string]$Target
    )

    foreach ($value in $Values) {
        if ([string]::Equals([string]$value, $Target, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Test-PurviewDlpAssignedIdentifier {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    # Exchange can emit an empty GUID before assigning an identifier.
    $identifier = [guid]::Empty
    return -not [guid]::TryParse($Value, [ref]$identifier) -or $identifier -ne [guid]::Empty
}

function Get-PurviewDlpKeywordDictionaryParameter {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters
    )

    $hasFileData = $BoundParameters.ContainsKey('FileData')
    $hasTerms = $BoundParameters.ContainsKey('Terms')
    if ($hasFileData -and $hasTerms) {
        throw 'Specify either -FileData or -Terms.'
    }
    if ($hasFileData -and -not $BoundParameters['FileData'].Length) {
        throw '-FileData must contain at least one byte.'
    }

    $parameters = Get-PurviewComplianceCommandParameter -Command $Command -BoundParameters $BoundParameters
    if ($hasTerms) {
        $keywords = @(foreach ($term in $BoundParameters['Terms']) {
            if (-not [string]::IsNullOrWhiteSpace($term)) {
                $term.Trim()
            }
        })
        if ($keywords.Count -eq 0) {
            throw '-Terms must contain at least one nonblank keyword.'
        }

        $parameters.Remove('Terms')
        $parameters.FileData = [System.Text.Encoding]::UTF8.GetBytes($keywords -join "`n")
    }
    return $parameters
}

function Assert-PurviewDlpPolicyStatusCollection {
    param([object]$Response, [int]$RecordCount)

    $invalid = 'Invalid or incomplete DLP policy status collection.'
    if ($null -eq $Response) { throw $invalid }

    $collection = $Response
    if ($Response -isnot [array]) {
        $fields = (Get-PurviewComplianceEnvelopeInfo -Record $Response).Fields
        if ($fields.Count -ne 1) { throw $invalid }
        $collection = $Response.($fields[0])
        $code = $Response.ResultCode
        $noContent = (($code -is [int] -or $code -is [long]) -and $code -eq 204) -or
            ($code -is [string] -and $code -eq '204')

        if ($null -ne $Response.LastPage -and ($Response.LastPage -isnot [bool] -or -not $Response.LastPage)) {
            throw $invalid
        }
        if ($noContent -and $RecordCount -gt 0) { throw $invalid }
        $properties = if ($Response -is [System.Collections.IDictionary]) {
            $Response.psbase.Keys
        }
        else {
            $Response.PSObject.Properties.Name
        }
        if ('HasMorePages' -in $properties -and ($Response.HasMorePages -isnot [bool] -or $Response.HasMorePages)) {
            throw $invalid
        }
        $nextLink = $Response.'@odata.nextLink'
        if ($null -ne $nextLink -and ($nextLink -isnot [string] -or -not [string]::IsNullOrWhiteSpace($nextLink))) {
            throw $invalid
        }
        foreach ($field in 'RecordCount', 'TotalResultCount') {
            if ($field -notin $properties) { continue }
            $count = $Response.$field
            if (($count -isnot [int] -and $count -isnot [long]) -or $count -notin -1, $RecordCount) {
                throw $invalid
            }
        }
        if ($noContent -and $fields[0] -eq 'ResultData' -and $null -eq $collection) { return }
    }

    # The shared resolver drops null rows and accepts singletons for other getters.
    if ($collection -isnot [array] -or $collection.Length -ne $RecordCount) { throw $invalid }
}

function ConvertTo-PurviewDlpCompliancePolicyStatus {
    param([object]$Record, [string]$Identity)

    # The envelope check ignores domain-specific ResultCode fields in nested objects.
    if ($null -ne $Record.ResultCode -and (Test-PurviewComplianceAdminError -Response $Record)) {
        throw 'Purview reported an error in a DLP policy status record.'
    }
    $guid = Get-PurviewComplianceAssignedGuid -Value $Record.Guid
    if (-not $guid -or $Record.Name -isnot [string] -or [string]::IsNullOrWhiteSpace($Record.Name)) {
        throw 'DLP policy status requires a valid policy GUID and name.'
    }

    $status = [ordered]@{
        PSTypeName = 'PurviewPortal.DlpCompliancePolicyStatus'
        Name       = $Record.Name
        Guid       = $guid
    }
    foreach ($field in 'Mode', 'DistributionStatus', 'DistributionSyncStatus', 'SimulationStatus') {
        $value = $Record.$field
        if ($null -ne $value -and ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value))) {
            throw "Invalid DLP policy status field '$field'."
        }
        $status[$field] = $value
    }
    foreach ($field in 'ExpectedLocations', 'CompletedLocations', 'FailedLocations') {
        $value = $Record.$field
        if ($null -ne $value -and (($value -isnot [long] -and $value -isnot [int]) -or $value -lt 0)) {
            throw "Invalid DLP policy location count '$field'."
        }
        $status[$field] = $value
    }

    if ($Identity) {
        $identifiers = foreach ($field in 'Name', 'DisplayName', 'Identity', 'PolicyId', 'Guid', 'ImmutableId', 'Id') {
            $value = $Record.$field
            if ($value -is [string] -or $value -is [guid]) { $value }
        }
        if (-not (Test-PurviewDlpIdentifier -Values $identifiers -Target $Identity)) { return }
    }
    [pscustomobject]$status
}

function Get-PurviewDlpAdminRequest {
    param([string]$TenantId)

    return @{
        RefererPath       = '/datalossprevention/policies'
        ClientPage        = 'datalosspreventionpolicies@mip'
        TenantId          = $TenantId
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }
}

function Get-PurviewDlpRuleGuid {
    param($Record)

    $guid = Get-PurviewComplianceAssignedGuid -Value $Record.Guid
    if (-not $guid -or ($null -ne $Record.ExchangeObjectId -and
            (Get-PurviewComplianceAssignedGuid -Value $Record.ExchangeObjectId) -ne $guid)) {
        throw 'Invalid or conflicting DLP rule identifiers.'
    }
    return $guid
}

function Assert-PurviewDlpRuleParent {
    param($Record, [guid]$PolicyGuid, [switch]$Scoped)

    foreach ($field in 'Policy', 'PolicyGuid', 'PolicyId') {
        $value = $Record.$field
        # Only the scoped Policy establishes ownership. Inventory can carry a zero placeholder.
        if (-not ($Scoped -and $field -eq 'Policy') -and
            ($null -eq $value -or ($value -is [string] -and [string]::IsNullOrWhiteSpace($value)) -or
             (($value -is [string] -or $value -is [guid]) -and ($value -as [guid]) -eq [guid]::Empty))) {
            continue
        }
        if ((Get-PurviewComplianceAssignedGuid -Value $value) -ne $PolicyGuid.ToString()) {
            throw 'Invalid or conflicting DLP rule parent.'
        }
    }
}

function Get-PurviewScopedDlpRule {
    param([guid]$PolicyGuid, [string]$TenantId, [string]$Identity)

    $ErrorActionPreference = 'Stop'
    try {
        $session = $script:purviewPortalSession
        $guard = @{
            Epoch              = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
            ConnectionTenantId = Resolve-PurviewSessionTenantId
        }
        $tenant = Resolve-PurviewSessionTenantId -WebSession $session -TenantId $TenantId
        if (-not $session -or [string]::IsNullOrWhiteSpace($tenant)) { throw 'Missing session or tenant.' }

        $readOptions = @{
            WebSession              = $session
            RequireHttp200          = $true
            PreserveJsonArray       = $true
            PreserveJsonDateStrings = $true
        }
        $request = Get-PurviewDlpAdminRequest -TenantId $tenant
        $parameters = @{ policy = $PolicyGuid.ToString() }
        Assert-PurviewConnectionNotDisconnected @guard
        $response = Invoke-PurviewAdminApiCommand @request -CmdletName 'Get-DlpComplianceRule' -Parameters $parameters @readOptions
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        Assert-PurviewCollectionEnvelope -Response $response -Field 'value'
        $scoped = @(Resolve-PurviewPolicyCollection -Response $response -ResourceName GetDlpComplianceRule)
        $seen = @{}
        $keys = foreach ($rule in $scoped) {
            Assert-PurviewDlpRuleParent -Record $rule -PolicyGuid $PolicyGuid -Scoped
            $key = Get-PurviewDlpRuleGuid -Record $rule
            if ($seen.ContainsKey($key)) { throw 'Duplicate scoped rule.' }
            $seen[$key] = $true
            $key
        }

        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        $response = Invoke-PurviewRegisteredRoute -Name GetDlpComplianceRule -TenantId $tenant -ValidateJsonMemberNames @readOptions
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        $inventory = @(Resolve-PurviewPolicyCollection -Response $response -ResourceName GetDlpComplianceRule)
        $index = @{}
        foreach ($rule in $inventory) {
            $key = Get-PurviewDlpRuleGuid -Record $rule
            if ($index.ContainsKey($key)) { throw 'Ambiguous inventory rule.' }
            $index[$key] = $rule
        }

        $rows = foreach ($key in $keys) {
            $rule = $index[$key]
            if ($rule.Name -isnot [string] -or [string]::IsNullOrWhiteSpace($rule.Name) -or
                $rule.Name -match '[\p{Cc}\p{Zl}\p{Zp}]') {
                throw 'Missing inventory rule or invalid name.'
            }
            Assert-PurviewDlpRuleParent -Record $rule -PolicyGuid $PolicyGuid
            [pscustomobject]@{
                PSTypeName = 'PurviewPortal.DlpComplianceRuleRelationship'
                Name       = $rule.Name
                Guid       = [guid]$key
                Policy     = $PolicyGuid
            }
        }
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw 'Unable to verify DLP rule relationships. Check the portal connection and retry with complete, consistent rule data.'
    }

    $identityGuid = Get-PurviewComplianceAssignedGuid -Value $Identity
    foreach ($row in $rows) {
        if (-not $Identity -or $row.Guid.ToString() -eq $identityGuid) {
            $row
            continue
        }
        $rule = $index[$row.Guid.ToString()]
        foreach ($field in 'Name', 'DisplayName', 'Identity', 'RuleId', 'Guid', 'ImmutableId', 'Id') {
            $value = $rule.$field
            if (($value -is [string] -or $value -is [guid]) -and
                [string]::Equals([string]$value, $Identity, [StringComparison]::OrdinalIgnoreCase)) {
                $row
                break
            }
        }
    }
}
