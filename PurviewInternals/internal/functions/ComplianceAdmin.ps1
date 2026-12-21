function Get-PurviewComplianceIdentifier {
    param([object]$Value)

    if ($Value -isnot [string] -and $Value -isnot [guid] -and
        $Value -isnot [int] -and $Value -isnot [long]) {
        return
    }

    $text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($text)) {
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

function Resolve-PurviewCompliancePipelineIdentity {
    [CmdletBinding(DefaultParameterSetName = 'Identity')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity')]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [string[]]$ResourceIdProperty,

        [switch]$IncludeSourceField
    )

    if ($PSCmdlet.ParameterSetName -eq 'Identity') {
        if (-not (Get-PurviewComplianceIdentifier -Value $Identity)) {
            throw 'Supply a name or an assigned identity.'
        }
        if ($IncludeSourceField) {
            return [pscustomobject]@{ Identity = $Identity; SourceField = $null }
        }
        return $Identity
    }

    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [System.Collections.IDictionary]) {
        throw 'Supply a single compliance record or response envelope. Pipe records individually to process a collection.'
    }

    $identityFields = @('Identity', 'Guid', 'ImmutableId', 'Name', 'DisplayName', 'ScopeId', 'SegmentId', 'PolicyId') + $ResourceIdProperty
    $properties = if ($InputObject -is [System.Collections.IDictionary]) { $InputObject.psbase.Keys } else { $InputObject.PSObject.Properties.Name }
    $envelopeFields = @('ResultData', 'value').Where({ $_ -in $properties })
    if ($envelopeFields.Count -gt 1 -or
        ($envelopeFields.Count -and $identityFields.Where({ $_ -in $properties }, 'First').Count)) {
        throw 'Ambiguous compliance input. Supply a record or an envelope containing records.'
    }

    $records = @($InputObject)
    if ($envelopeFields.Count) {
        $collection = $InputObject.($envelopeFields[0])
        if ($null -ne $collection -and $collection -isnot [System.Collections.IList]) {
            throw 'A compliance response envelope must contain a collection of records.'
        }
        $records = $collection
    }

    $identityOrder = @('Identity', 'Guid') + $ResourceIdProperty + @('ImmutableId', 'Name', 'DisplayName')
    foreach ($record in $records) {
        if ($null -eq $record -or
            ($record -is [System.Collections.IEnumerable] -and $record -isnot [System.Collections.IDictionary])) {
            throw 'A compliance response envelope must contain individual records.'
        }

        $recordProperties = if ($record -is [System.Collections.IDictionary]) { $record.psbase.Keys } else { $record.PSObject.Properties.Name }
        if ('ResultData' -in $recordProperties -or 'value' -in $recordProperties) {
            throw 'A compliance response envelope must contain records without nested envelopes.'
        }

        $resolved = foreach ($field in $identityOrder) {
            $candidate = Get-PurviewComplianceIdentifier -Value $record.$field
            if ($candidate) {
                [pscustomobject]@{ Identity = $candidate; SourceField = $field }
                break
            }
        }
        if (-not $resolved) {
            throw 'The compliance input contains a record without an identity.'
        }
        if ($IncludeSourceField) {
            $resolved
        }
        else {
            $resolved.Identity
        }
    }
}

function Get-PurviewComplianceCommandParameter {
    param(
        [System.Management.Automation.CommandInfo]$Command,

        [System.Collections.IDictionary]$BoundParameters,

        [hashtable]$ParameterMap = @{},

        [string[]]$JsonParameter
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
        $parameters[$commandKey] = $BoundParameters[$key]
    }

    $reservedNames = @('Identity', 'Name', 'CmdletName', 'CmdletInput', 'Parameters', 'AdditionalHeaders', 'RefererPath', 'ClientPage', 'WebSession', 'RawResponse') +
        $localParameters + @($Command.Parameters.psbase.Keys) + @($Command.Parameters.psbase.Values.Aliases) +
        @($ParameterMap.psbase.Values) + @($BoundParameters.psbase.Keys)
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

function Get-PurviewComplianceAdminRecord {
    param(
        [object]$Response,

        [switch]$IncludeEnvelope
    )

    foreach ($item in $Response) {
        foreach ($payload in (ConvertFrom-PurviewJsonValue -Value $item)) {
            if ($payload -is [System.Collections.IList]) {
                Get-PurviewComplianceAdminRecord -Response $payload -IncludeEnvelope:$IncludeEnvelope
                continue
            }

            $properties = if ($payload -is [System.Collections.IDictionary]) { $payload.psbase.Keys } else { $payload.PSObject.Properties.Name }
            $envelopeFields = @('value', 'ResultData').Where({ $_ -in $properties })
            if (($IncludeEnvelope -or $envelopeFields.Count -eq 0) -and
                ($payload -is [System.Collections.IDictionary] -or
                    $payload.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject])) {
                $payload
            }
            foreach ($field in $envelopeFields) {
                Get-PurviewComplianceAdminRecord -Response $payload.$field -IncludeEnvelope:$IncludeEnvelope
            }
        }
    }
}

function Test-PurviewComplianceAdminErrorData {
    param([object]$Value)

    if ($Value -is [System.Collections.IDictionary]) {
        $Value = [pscustomobject]$Value
    }
    if ($Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
        foreach ($property in $Value.PSObject.Properties) {
            if ($property.Value -isnot [string] -or -not [string]::IsNullOrWhiteSpace($property.Value)) {
                return $true
            }
        }
        return $false
    }
    if ($Value -is [System.Collections.ICollection]) {
        return $Value.psbase.Count -gt 0
    }
    return -not [string]::IsNullOrWhiteSpace([string]$Value)
}

function Test-PurviewComplianceAdminError {
    param([object]$Response)

    foreach ($payload in (Get-PurviewComplianceAdminRecord -Response $Response -IncludeEnvelope)) {
        # The transport helper treats any ErrorData object nested in value as an
        # error. Check each node separately so empty templates can be ignored.
        $errorFields = [pscustomobject]@{
            error        = $payload.error
            ErrorMessage = $payload.ErrorMessage
            Message      = if ($null -ne $payload.ResultStatus) { $payload.Message }
            ResultStatus = $payload.ResultStatus
        }
        if ($payload.ResultStatus -in 'Failed', 'Failure', 'Error' -or
            (Test-PurviewComplianceAdminErrorData -Value $payload.ErrorData) -or
            (Get-PurviewAdminApiErrorMessage -Response $errorFields)) {
            return $true
        }
    }
    return $false
}

function Get-PurviewComplianceAssignedGuid {
    param([object]$Value)

    $identifier = [guid]::Empty
    if (($Value -is [guid] -or $Value -is [string]) -and
        [guid]::TryParse([string]$Value, [ref]$identifier) -and $identifier -ne [guid]::Empty) {
        return $identifier.ToString()
    }
}

function Invoke-PurviewComplianceAdminChange {
    param(
        [string]$CmdletName,

        [hashtable]$Parameters,

        [string]$RefererPath,

        [string]$ClientPage,

        [string]$TenantId,

        [hashtable]$ConnectionGuard = @{
            Epoch = $script:purviewDisconnectEpoch
            ConnectionRevision = $script:purviewConnectionRevision
        },

        [switch]$PassThru,

        [string]$ReadbackCmdlet,

        [string]$ReadbackIdentity,

        [string]$ReadbackIdentitySource,

        [string[]]$ResourceIdProperty,

        [ValidateRange(0, 1500)]
        [int]$ReadbackRetryDelayMs = 1500
    )

    $adminRequest = @{
        RefererPath = $RefererPath
        ClientPage = $ClientPage
        TenantId = $TenantId
        AdditionalHeaders = @{
            'x-clientpkgversion' = '1.1.722.14'
            'x-servicetype'      = 'Ucc'
        }
    }

    Assert-PurviewConnectionNotDisconnected @ConnectionGuard
    try {
        $response = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $CmdletName -Parameters $Parameters
    }
    catch {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        throw
    }
    Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch

    if (Test-PurviewComplianceAdminError -Response $response) {
        throw "Purview reported that $CmdletName failed."
    }
    if (-not $PassThru) {
        return
    }

    $readbackFailure = "$CmdletName completed, but PassThru could not confirm a unique record."
    $stableFields = @($ResourceIdProperty) + @('Guid', 'ImmutableId', 'ExchangeObjectId', 'Id')
    $guidFields = @('Identity') + $stableFields
    $writeRecords = @(Get-PurviewComplianceAdminRecord -Response $response -IncludeEnvelope)
    $writeIdentifiers = @{}
    foreach ($field in $guidFields) {
        $identifiers = @(
            foreach ($record in $writeRecords) {
                if ($field -eq 'Identity') {
                    Get-PurviewComplianceAssignedGuid -Value $record.$field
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

    $targetGuid = Get-PurviewComplianceAssignedGuid -Value $Parameters['Identity']
    $guidSource = if ($ReadbackIdentitySource -in $guidFields) { $ReadbackIdentitySource }
    if ($targetGuid -and $guidSource) {
        $writeSourceGuid = Get-PurviewComplianceAssignedGuid -Value $writeIdentifiers[$guidSource]
        if ($writeSourceGuid -and $writeSourceGuid -ne $targetGuid) {
            throw $readbackFailure
        }
    }

    $readbackParameters = @{ Identity = $ReadbackIdentity }
    $expectedIdentity = Get-PurviewComplianceIdentifier -Value $ReadbackIdentity
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        if ($attempt -gt 1 -and $ReadbackRetryDelayMs -gt 0) {
            Start-Sleep -Milliseconds $ReadbackRetryDelayMs
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard -AfterDispatch
        }

        try {
            $readback = Invoke-PurviewAdminApiCommand @adminRequest -CmdletName $ReadbackCmdlet -Parameters $readbackParameters
            $readbackRejected = Test-PurviewComplianceAdminError -Response $readback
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

        $verifiedRecords = @(
            :candidate foreach ($record in (Get-PurviewComplianceAdminRecord -Response $readback)) {
                # A secondary identifier can differ from the target GUID. Only
                # compare fields corroborated by the write response.
                $matchedWriteIdentifier = $false
                foreach ($field in $writeIdentifiers.psbase.Keys) {
                    $actualId = if ($field -eq 'Identity') {
                        Get-PurviewComplianceAssignedGuid -Value $record.$field
                    }
                    else {
                        Get-PurviewComplianceIdentifier -Value $record.$field
                    }
                    if (-not $actualId) {
                        continue
                    }
                    if (-not [string]::Equals($actualId, $writeIdentifiers[$field], [StringComparison]::OrdinalIgnoreCase)) {
                        continue candidate
                    }
                    $matchedWriteIdentifier = $true
                }

                if ($targetGuid) {
                    if ($guidSource) {
                        $actualSourceGuid = Get-PurviewComplianceAssignedGuid -Value $record.$guidSource
                        if ($actualSourceGuid -and $actualSourceGuid -ne $targetGuid) {
                            continue
                        }
                    }
                    foreach ($field in $guidFields) {
                        if ((Get-PurviewComplianceAssignedGuid -Value $record.$field) -eq $targetGuid) {
                            $record
                            break
                        }
                    }
                    continue
                }

                if ($writeIdentifiers.psbase.Count) {
                    if ($matchedWriteIdentifier) {
                        $record
                    }
                    continue
                }

                foreach ($field in (@('Identity', 'Name', 'DisplayName') + $stableFields)) {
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
            return $verifiedRecords[0]
        }
    }

    throw $readbackFailure
}
