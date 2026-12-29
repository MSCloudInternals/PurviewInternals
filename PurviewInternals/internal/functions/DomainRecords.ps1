function Assert-PurviewCatalogSearchResponse {
    param($Response)

    if ($Response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject] -or
        $Response.value -isnot [array] -or $null -ne $Response.error -or $null -ne $Response.ErrorData) {
        throw 'Purview returned an invalid Catalog search response.'
    }

    foreach ($row in $Response.value) {
        if ($row.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
            throw 'Purview returned an invalid result in the Catalog search response.'
        }
    }
}

function ConvertTo-PurviewAuditSearchSummary {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $SearchResult
    )

    $records = @($SearchResult.Records | Where-Object { $null -ne $_ })
    $creationTimes = @(
        foreach ($record in $records) {
            foreach ($field in 'CreatedTimeUtc', 'CreationTime', 'CreationDate') {
                $timestamp = ConvertFrom-PurviewDateTimeValue $record.$field
                if ($null -ne $timestamp) {
                    $timestamp
                    break
                }
            }
        }
    )
    $sortedCreationTimes = @($creationTimes | Sort-Object)
    $operations = @($records | ForEach-Object { if ($_.PSObject.Properties['Operation']) { [string]$_.Operation } } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    $workloads = @($records | ForEach-Object { if ($_.PSObject.Properties['Workload']) { [string]$_.Workload } } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    $users = @(
        $records | ForEach-Object {
            if (-not [string]::IsNullOrWhiteSpace([string]$_.SearchUser)) {
                [string]$_.SearchUser
            } elseif ($_.PSObject.Properties['UserId'] -and -not [string]::IsNullOrWhiteSpace([string]$_.UserId)) {
                [string]$_.UserId
            } elseif ($_.PSObject.Properties['UserKey'] -and -not [string]::IsNullOrWhiteSpace([string]$_.UserKey)) {
                [string]$_.UserKey
            } elseif ($_.PSObject.Properties['Actor'] -and -not [string]::IsNullOrWhiteSpace([string]$_.Actor)) {
                [string]$_.Actor
            }
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique
    )

    return [pscustomobject][ordered]@{
        PSTypeName   = 'PurviewPortal.AuditSearchSummary'
        RecordCount             = $SearchResult.RecordCount
        TotalCount              = $SearchResult.TotalCount
        PageNumber              = $SearchResult.PageNumber
        TotalPages              = $SearchResult.TotalPages
        PageSize                = $SearchResult.PageSize
        CurrentPageResultCount  = $SearchResult.CurrentPageResultCount
        ResultIndexOffset       = $SearchResult.ResultIndexOffset
        HasMorePages            = $true -eq (ConvertFrom-PurviewBooleanValue $SearchResult.HasMorePages)
        ContinuationToken       = $SearchResult.ContinuationToken
        EarliestCreationTime    = if ($sortedCreationTimes.Count -gt 0) { $sortedCreationTimes[0] } else { $null }
        LatestCreationTime      = if ($sortedCreationTimes.Count -gt 0) { $sortedCreationTimes[-1] } else { $null }
        UniqueOperationCount    = $operations.Count
        UniqueWorkloadCount     = $workloads.Count
        UniqueUserCount         = $users.Count
        AuditSearchRequestMetadata = $SearchResult.AuditSearchRequestMetadata
        Raw                     = $SearchResult
    }
}

function ConvertTo-PurviewInsiderRiskCustomIndicatorRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $Indicator
    )

    $name = foreach ($propertyName in 'displayName', 'DisplayName', 'name', 'Name', 'title', 'Title') {
        if ($Indicator.PSObject.Properties[$propertyName] -and -not [string]::IsNullOrWhiteSpace([string]$Indicator.$propertyName)) {
            [string]$Indicator.$propertyName
            break
        }
    }

    $id = foreach ($propertyName in 'id', 'Id', 'indicatorId', 'IndicatorId') {
        if ($Indicator.PSObject.Properties[$propertyName] -and -not [string]::IsNullOrWhiteSpace([string]$Indicator.$propertyName)) {
            [string]$Indicator.$propertyName
            break
        }
    }

    $type = $null
    if ($Indicator.PSObject.Properties['inputConfig'] -and $null -ne $Indicator.inputConfig -and $Indicator.inputConfig.PSObject.Properties['Type']) {
        $type = [string]$Indicator.inputConfig.Type
    } elseif ($Indicator.PSObject.Properties['type']) {
        $type = [string]$Indicator.type
    } elseif ($Indicator.PSObject.Properties['Type']) {
        $type = [string]$Indicator.Type
    }

    $isDeleted = $null
    foreach ($propertyName in 'isDeleted', 'IsDeleted', 'deleted', 'Deleted') {
        if ($Indicator.PSObject.Properties[$propertyName]) {
            $isDeleted = ConvertFrom-PurviewBooleanValue $Indicator.$propertyName
            break
        }
    }

    return [pscustomobject][ordered]@{
        Name      = $name
        Id        = $id
        Type      = $type
        IsDeleted = $isDeleted
        Raw       = $Indicator
    }
}

function ConvertTo-PurviewInsiderRiskPolicyScoringRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $ScoringDefault
    )

    function Get-GroupingCategoryCount {
        param($Categories)

        if ($Categories -isnot [array]) { return $null }
        return @($Categories | Where-Object { $null -ne $_ }).Count
    }

    return [pscustomobject][ordered]@{
        Scenario                                 = [string]$ScoringDefault.scenario
        TriggerGroupingCategoryCount             = Get-GroupingCategoryCount $ScoringDefault.triggerGroupingCategories
        IndicatorGroupingCategoryCount           = Get-GroupingCategoryCount $ScoringDefault.indicatorGroupingCategories
        ExtensibleIndicatorGroupingCategoryCount = Get-GroupingCategoryCount $ScoringDefault.extensibleIndicatorGroupingCategories
        ExtensibleTriggerGroupingCategoryCount   = Get-GroupingCategoryCount $ScoringDefault.extensibleTriggerGroupingCategories
        Raw                                      = $ScoringDefault
    }
}

function ConvertTo-PurviewRoleRecord {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $RoleDefinition,

        $RoleIdentifier = $RoleDefinition.RoleIdentifier
    )

    $builtIn = ConvertFrom-PurviewBooleanValue $RoleDefinition.IsBuiltIn
    $allowedActions = @(
        $RoleDefinition.RolePermissions.AllowedResourceActions |
            ForEach-Object { [string]$_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Sort-Object -Unique
    )

    return [pscustomobject][ordered]@{
        DisplayName        = [string]$RoleDefinition.DisplayName
        Name               = [string]$RoleIdentifier.Name
        RoleId             = [string]$RoleIdentifier.RoleId
        RoleType           = [string]$RoleIdentifier.RoleType
        Description        = [string]$RoleDefinition.Description
        IsEnabled          = ConvertFrom-PurviewBooleanValue $RoleDefinition.IsEnabled
        IsBuiltIn          = $true -eq $builtIn
        IsCustom           = $false -eq $builtIn
        AllowedActionCount = $allowedActions.Count
        AllowedActions     = $allowedActions
        Raw                = $RoleDefinition
    }
}

function Find-PurviewInformationBarrierRecord {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [object[]]$Records,

        [Parameter(Mandatory)]
        [string]$Identity,

        [Parameter(Mandatory)]
        [string[]]$IdentityProperties,

        [Parameter(Mandatory)]
        [string]$RecordType
    )

    $matchedRecords = @(
        $Records | Where-Object {
            $record = $_
            foreach ($propertyName in $IdentityProperties) {
                if ($record.PSObject.Properties.Name -notcontains $propertyName) {
                    continue
                }

                if ([string]::IsNullOrWhiteSpace([string]$record.$propertyName)) {
                    continue
                }

                if ([string]$record.$propertyName -eq $Identity) {
                    return $true
                }
            }

            return $false
        }
    )

    if ($matchedRecords.Count -eq 0) {
        throw "No Information Barriers $RecordType matched identity '$Identity'."
    }

    if ($matchedRecords.Count -gt 1) {
        throw "Multiple Information Barriers $RecordType records matched identity '$Identity'. Use a more specific identity."
    }

    return $matchedRecords[0]
}

function Resolve-PurviewInsiderRiskTenantId {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$RequestedTenantId
    )

    if (-not [string]::IsNullOrWhiteSpace($RequestedTenantId)) {
        return $RequestedTenantId
    }

    $connection = Get-PurviewConnection
    if ($connection -and $connection.PSObject.Properties['TenantId'] -and -not [string]::IsNullOrWhiteSpace([string]$connection.TenantId)) {
        return [string]$connection.TenantId
    }

    throw 'A TenantId is required for Insider Risk settings when no active Purview connection is available.'
}

function Resolve-PurviewDataInsightsResult {
    param(
        $Response,

        [switch]$Raw,

        [string]$ResourceName,

        [switch]$ValidateRecordEnvelope,

        [string[]]$OpaqueRowFields
    )

    if ($Raw) {
        # Preserve the top-level response shape, including an empty array or null.
        return ,$Response
    }

    if ($null -eq $Response) {
        return
    }

    if (Test-PurviewComplianceAdminError -Response $Response -OpaqueRowFields $OpaqueRowFields) {
        throw "Purview DataInsights reported an error for '$ResourceName'."
    }

    if ($ValidateRecordEnvelope) {
        $envelope = Get-PurviewComplianceEnvelopeInfo -Record $Response
        $properties = if ($Response -is [System.Collections.IDictionary]) { $Response.psbase.Keys } else { $Response.PSObject.Properties.Name }
        if (('value' -in $properties -and 'ResultData' -in $properties) -or
            ($envelope.HasIdentity -and ($envelope.Fields.Count -or 'ResultData' -in $properties))) {
            throw "Ambiguous Purview DataInsights response for '$ResourceName'."
        }

        $recordsToValidate = if ($envelope.Fields.Count) { ,$Response.($envelope.Fields[0]) } else { ,$Response }
        foreach ($record in $recordsToValidate) {
            if ($null -ne $record -and (
                    ($record -isnot [System.Collections.IDictionary] -and
                        $record.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) -or
                    (Get-PurviewComplianceEnvelopeInfo -Record $record).Fields.Count)) {
                throw "Invalid record collection in the Purview DataInsights response for '$ResourceName'."
            }
        }
    }

    if ($Response -is [array]) {
        return $Response | Where-Object { $null -ne $_ }
    }

    $properties = if ($Response -is [System.Collections.IDictionary]) {
        $Response.psbase.Keys
    }
    else {
        $Response.PSObject.Properties.Name
    }

    if ('ResultData' -in $properties) {
        if ($null -ne $Response.ResultData) {
            return $Response.ResultData | Where-Object { $null -ne $_ }
        }
        return
    }

    Resolve-PurviewProxyCollection -Response $Response
}

function Assert-PurviewPolicyCompletion {
    param(
        $Payload,
        [string]$Invalid,
        [int]$RecordCount,
        [ValidateSet('StrictReport', 'Retention')][string]$ResultCodeMode = 'StrictReport',
        [switch]$Envelope,
        [switch]$StrictCounts
    )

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
        if ($field -in $properties -and ($Payload.$field -isnot [bool] -or $Payload.$field)) { throw $Invalid }
    }
    foreach ($field in '@odata.nextLink', 'NextLink', 'ContinuationToken', 'NextPageToken') {
        $token = $Payload.$field
        if ($null -ne $token -and ($token -isnot [string] -or -not [string]::IsNullOrWhiteSpace($token))) {
            throw $Invalid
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
    if ($ResultCodeMode -eq 'StrictReport') {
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
    param(
        $Response,
        [string]$ResourceName = 'RetentionPolicy',
        [string]$InvalidMessage = 'Invalid or incomplete policy collection.',
        [ValidateSet('StrictReport', 'Retention')][string]$ResultCodeMode = 'StrictReport',
        [switch]$StrictCounts,
        [switch]$Detail,
        [string[]]$OpaqueRowFields
    )

    if ($null -eq $Response) { throw $InvalidMessage }
    $records = @(Resolve-PurviewDataInsightsResult -Response $Response -ResourceName $ResourceName `
        -ValidateRecordEnvelope -OpaqueRowFields $OpaqueRowFields)
    if ($Detail) {
        Assert-PurviewCollectionEnvelope -Response $Response -Field 'value'
        if ($records.Count -ne 1) { throw $InvalidMessage }
    }
    $collection = $Response
    if ($Response -isnot [array]) {
        $fields = (Get-PurviewComplianceEnvelopeInfo -Record $Response).Fields
        if ($fields.Count -ne 1) { throw $InvalidMessage }
        $collection = $Response.($fields[0])
        Assert-PurviewPolicyCompletion -Payload $Response -Invalid $InvalidMessage -RecordCount $records.Count `
            -ResultCodeMode $ResultCodeMode -Envelope -StrictCounts:$StrictCounts
        if ($Response.ResultCode -eq 204) {
            if ($records.Count) { throw $InvalidMessage }
            if ($null -eq $collection -and $fields[0] -eq 'ResultData') { return }
        }
    }
    if ($collection -isnot [array] -or $collection.Length -ne $records.Count) { throw $InvalidMessage }
    foreach ($record in $records) {
        Assert-PurviewPolicyCompletion -Payload $record -Invalid $InvalidMessage -RecordCount 1 `
            -ResultCodeMode $ResultCodeMode -StrictCounts:$StrictCounts
        # Rows with opaque fields were already checked in context during the collection scan.
        if ($OpaqueRowFields.Count -eq 0 -and $null -ne $record.ResultCode -and
            (Test-PurviewComplianceAdminError -Response $record)) { throw $InvalidMessage }
    }
    $records
}

function Assert-PurviewCommunicationResponse {
    param([object]$Response, [switch]$Collection)

    $metadata = $Response
    if (-not $Collection) {
        if ($Response -isnot [Collections.IDictionary] -and
            $Response.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new('Expected a Communication Compliance response object.'),
                'PurviewCommunicationResponseInvalid', 'InvalidData', $null)
        }
        # A setting's Value can contain arbitrary configuration JSON.
        $metadata = @{}
        foreach ($field in 'ResultCode', 'ResultStatus', 'ErrorMessage', 'ErrorData', 'error', 'innererror', 'Errors') {
            $metadata[$field] = $Response.$field
        }
    }
    if (Test-PurviewComplianceAdminError -Response $metadata) {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Purview reported a Communication Compliance service error.'),
            'PurviewCommunicationResponseInvalid', 'InvalidData', $null)
    }
    if ($Collection) {
        if ($Response -is [array]) {
            Assert-PurviewObjectCollection -Records $Response -Field 'value'
        }
        else {
            Assert-PurviewCollectionEnvelope -Response $Response -Field 'value'
        }
    }
}

function Assert-PurviewCollectionEnvelope {
    param(
        [object]$Response,
        [string]$Field
    )

    if ($Response -is [System.Collections.IDictionary]) {
        $fields = $Response.psbase.Keys
    }
    elseif ($Response.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
        $fields = $Response.PSObject.Properties.Name
    }
    else {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Invalid Purview response. Expected an object containing '$Field'."),
            'PurviewCollectionResponseInvalid', 'InvalidData', $null)
    }

    # Only inspect envelope metadata. A record can describe errors in its own domain.
    foreach ($name in $fields) {
        if ($name -eq 'error' -or ($name -in 'ErrorData', 'ErrorMessage' -and
                (Test-PurviewComplianceAdminErrorData -Value $Response.$name))) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Purview returned error metadata with the '$Field' collection."),
                'PurviewCollectionResponseInvalid', 'InvalidData', $null)
        }
    }

    if ($Field -cnotin $fields -or $Response.$Field -isnot [array]) {
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Invalid Purview response. Expected an array in '$Field'."),
            'PurviewCollectionResponseInvalid', 'InvalidData', $null)
    }
    Assert-PurviewObjectCollection -Records $Response.$Field -Field $Field
}

function Assert-PurviewObjectCollection {
    param(
        [object[]]$Records,
        [string]$Field
    )

    foreach ($record in $Records) {
        if ($record -isnot [System.Collections.IDictionary] -and
            $record.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
            throw [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Invalid Purview response. Expected objects in '$Field'."),
                'PurviewCollectionResponseInvalid', 'InvalidData', $null)
        }
    }
}

function Resolve-PurviewProxyCollection {
    param(
        $Response,

        [switch]$Raw
    )

    if ($Raw) {
        return ,$Response
    }

    $records = $Response
    if ($null -ne $Response -and $Response -isnot [System.Collections.IList]) {
        $properties = if ($Response -is [System.Collections.IDictionary]) {
            $Response.psbase.Keys
        }
        else {
            $Response.PSObject.Properties.Name
        }

        if ('value' -in $properties) {
            $value = $Response.value
            $hasRecordIdentity = 'Id' -in $properties -or 'Identity' -in $properties -or
                'Name' -in $properties -or 'DisplayName' -in $properties
            # Some envelopes contain one object directly or use null for an empty collection.
            if ($value -is [System.Collections.IList] -or (-not $hasRecordIdentity -and
                    ($null -eq $value -or $value -is [System.Collections.IDictionary] -or
                        $value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]))) {
                $records = $value
            }
        }
    }

    foreach ($record in $records) {
        if ($null -ne $record) {
            $record
        }
    }
}

function Resolve-PurviewRecordCollection {
    param(
        [object]$Response,

        [Parameter(Mandatory)]
        [string[]]$RecordProperties,

        [string[]]$AdditionalEnvelopeIdentityProperties = @(),

        [switch]$PreserveJsonDateStrings,

        [switch]$RequireValueArray,

        [switch]$SkipNullRecord,

        [switch]$AllowScalarResultData,

        [switch]$AllowNestedResultData
    )

    if ($null -eq $Response) {
        return
    }

    if (Test-PurviewComplianceAdminError -Response $Response) {
        throw 'Purview reported a record collection error.'
    }

    # Identity fields can make an envelope ambiguous without making an object a valid record.
    $envelopeIdentityProperties = $RecordProperties + $AdditionalEnvelopeIdentityProperties
    $records = $Response
    for ($level = 0; $null -ne $records -and $records -isnot [System.Collections.IList]; $level++) {
        $envelope = Get-PurviewComplianceEnvelopeInfo -Record $records -StableIdentityField $envelopeIdentityProperties
        $properties = if ($records -is [System.Collections.IDictionary]) { $records.psbase.Keys } else { $records.PSObject.Properties.Name }
        if ($RequireValueArray -and 'value' -in $properties -and $records.value -isnot [System.Collections.IList]) {
            if (-not $envelope.Fields.Count) {
                throw 'Invalid record in the Purview collection response.'
            }
            throw 'Invalid Purview record collection envelope.'
        }
        $hasResultData = 'ResultData' -in $properties -and -not (
            $AllowScalarResultData -and -not $envelope.Fields.Count -and $records.ResultData -is [string] -and
            $RecordProperties.Where({ $_ -in $properties }, 'First').Count)
        if (('value' -in $properties -and $hasResultData) -or
            ($envelope.HasIdentity -and ($envelope.Fields.Count -or $hasResultData))) {
            throw 'Ambiguous Purview record collection response.'
        }
        if ($hasResultData -and -not $envelope.Fields.Count) {
            throw 'Invalid Purview record collection envelope.'
        }
        if (-not $envelope.Fields.Count) {
            break
        }
        $field = $envelope.Fields[0]
        if ($level -gt 0 -and $field -ne 'value') {
            throw 'Invalid Purview record collection envelope.'
        }
        $records = $records.$field
        if ($records -is [string]) {
            $records = ConvertFrom-PurviewComplianceEnvelopeJson -Value $records -PreserveJsonDateStrings:$PreserveJsonDateStrings
        }
        # Some rule package responses wrap the collection in ResultData.value.
        if (-not ($AllowNestedResultData -and $level -eq 0 -and $field -eq 'ResultData')) {
            break
        }
    }
    if ($null -eq $records) {
        return
    }

    # Buffer validation so an invalid member cannot follow already emitted records.
    foreach ($record in $records) {
        if ($SkipNullRecord -and $null -eq $record) {
            continue
        }
        $envelope = Get-PurviewComplianceEnvelopeInfo -Record $record -StableIdentityField $envelopeIdentityProperties
        if ($envelope.Fields.Count -gt 1) {
            throw 'Ambiguous compliance response. Multiple response envelopes are present.'
        }
        if (($record -isnot [System.Collections.IDictionary] -and
                $record.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) -or
            $envelope.Fields.Count) {
            throw 'Invalid record in the Purview collection response.'
        }
        $properties = if ($record -is [System.Collections.IDictionary]) { $record.psbase.Keys } else { $record.PSObject.Properties.Name }
        $hasResultData = 'ResultData' -in $properties -and -not ($AllowScalarResultData -and $record.ResultData -is [string])
        if ($hasResultData -or -not $RecordProperties.Where({ $_ -in $properties }, 'First').Count) {
            throw 'Invalid record in the Purview collection response.'
        }
    }

    foreach ($record in $records) {
        if (-not $SkipNullRecord -or $null -ne $record) {
            $record
        }
    }
}

function Assert-PurviewAuditReadConnection {
    param([hashtable]$Guard, [object]$Session)

    Assert-PurviewConnectionNotDisconnected @Guard
    $status = Get-PurviewConnection -Status
    if (-not [object]::ReferenceEquals($Session, $script:purviewPortalSession) -or
        -not $status.Connected -or $status.AccountVerification -cne 'Verified' -or
        $status.ResourceTenantVerification -cne 'Verified') {
        throw 'Audit event reads require the same verified account and resource tenant throughout.'
    }
}

function Find-PurviewAuditSearchJob {
    [CmdletBinding()]
    param(
        [object]$JobId,
        [string]$TenantId,
        [int]$PageSize = 150,
        [int]$MaxPages = 10,
        [hashtable]$EventGuard,
        [object]$Session
    )

    $ErrorActionPreference = 'Stop'
    $target = [guid]::Empty
    if (($JobId -isnot [string] -and $JobId -isnot [guid]) -or
        -not [guid]::TryParse($JobId, [ref]$target) -or $target -eq [guid]::Empty) {
        throw [ArgumentException]::new('Supply a nonempty audit search job GUID.')
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $token = ''
    $job = $null
    for ($number = 1; $number -le $MaxPages; $number++) {
        try {
            $page = Get-PurviewAuditSearchResult -TenantId $TenantId -PageSize $PageSize -ContinuationToken $token -RedactFailedJobErrors -ErrorAction Stop -Debug:$false -Verbose:$false
        }
        catch {
            throw [System.IO.IOException]::new('Could not read audit search history. Check the connection and access, then retry from the first page.')
        }

        if ($EventGuard) {
            Assert-PurviewAuditReadConnection -Guard $EventGuard -Session $Session
        }
        foreach ($row in $page.Records) {
            $id = [guid]::Empty
            if ($row.jobId -isnot [string] -or -not [guid]::TryParse($row.jobId, [ref]$id) -or $id -eq [guid]::Empty) {
                throw [System.IO.InvalidDataException]::new('Audit history contained an invalid job ID.')
            }
            if ($id -ne $target) { continue }
            if ($null -ne $job) {
                throw [System.IO.InvalidDataException]::new('Multiple audit history records matched the job ID.')
            }
            $job = $row
        }

        if (-not $page.HasMorePages) { break }
        $token = $page.ContinuationToken
        if (-not $seen.Add($token)) {
            throw [System.IO.InvalidDataException]::new('Audit history repeated a continuation token. Job lookup is incomplete.')
        }
        if ($number -eq $MaxPages) {
            throw [InvalidOperationException]::new('Audit history has more pages. Job lookup is incomplete at the MaxPages limit.')
        }
    }

    if ($null -eq $job) {
        throw [System.Management.Automation.ItemNotFoundException]::new('No matching job was found in visible audit search history.')
    }

    $requestId = [guid]::Empty
    if ($job.requestId -isnot [string] -or -not [guid]::TryParse($job.requestId, [ref]$requestId) -or
        $requestId -eq [guid]::Empty) {
        throw [System.IO.InvalidDataException]::new('The audit search job lacks a valid request ID.')
    }

    # Check the original matched row without changing the public job projection.
    if ($EventGuard -and ($job.isRecordCountLimitExceeded -isnot [bool] -or $job.isRecordCountLimitExceeded)) {
        throw 'Audit job record count limit exceeded or unverified.'
    }

    [pscustomobject]@{
        PSTypeName       = 'PurviewPortal.AuditSearchJob'
        JobId            = $target
        RequestId        = $requestId
        Status           = if ($job.status -is [string] -and $job.status -cmatch '\A[A-Za-z][A-Za-z0-9_]{0,63}\z') { $job.status }
        TotalItemCount   = if (($job.totalItemCount -is [int] -or $job.totalItemCount -is [long]) -and $job.totalItemCount -ge 0) { $job.totalItemCount }
        CreatedTimeUtc   = ConvertFrom-PurviewDateTimeValue $job.createdTimeUtc
        CompletedTimeUtc = ConvertFrom-PurviewDateTimeValue $job.completedTimeUtc
    }
}

function ConvertFrom-PurviewAuditEventPage {
    param($Response, $Job, [Collections.Generic.HashSet[guid]]$Seen = [Collections.Generic.HashSet[guid]]::new())

    $document = $null
    try {
        if ($Response.StatusCode -ne 200 -or $Response.Content -isnot [string] -or
            $null -eq $Response.Headers -or 'x-ms-continuationtoken' -in $Response.Headers.psbase.Keys) {
            throw 'Unexpected audit response.'
        }
        $options = [System.Text.Json.JsonDocumentOptions]@{ AllowDuplicateProperties = $false }
        $document = [System.Text.Json.JsonDocument]::Parse($Response.Content, $options)
        $root = $document.RootElement
        $rows = $root.GetProperty('pageResult')
        $token = $root.GetProperty('continuationToken').GetString()
        $remaining = $Job.TotalItemCount - $Seen.Count
        # Only full nonterminal pages and an exact terminal remainder are supported.
        if ($root.GetPropertyCount() -ne 9 -or
            $rows.GetArrayLength() -ne [Math]::Min(150L, [long]$remaining) -or
            [bool]$token -ne ($remaining -gt 150) -or
            ($token -and $token -cmatch '\A | \z|[^\x20-\x7e]') -or
            $root.GetProperty('auditSearchRequestMetadata').ValueKind -ne [System.Text.Json.JsonValueKind]::Null) {
            throw 'Unexpected audit envelope.'
        }
        # Even populated pages report zero for all six counters.
        foreach ($name in 'pageNumber','totalPages','pageSize','currentPageResultCount','resultIndexOffset','totalCount') {
            if ($root.GetProperty($name).GetInt64() -ne 0) {
                throw 'Unexpected audit counter.'
            }
        }

        $styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
        $events = foreach ($row in $rows.EnumerateArray()) {
            # Inspect names only. Never decode embedded audit data or identity fields.
            $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($property in $row.EnumerateObject()) {
                if (-not $names.Add($property.Name) -or $property.Name -in 'error','errors','errorMessage','errorData') {
                    throw 'Ambiguous or failed audit record.'
                }
            }
            $id = [guid]::Empty
            $created = [datetime]::MinValue
            $operation = $row.GetProperty('operation').GetString()
            $recordType = $row.GetProperty('recordType').GetInt32()
            if (-not [guid]::TryParseExact($row.GetProperty('recordId').GetString(), 'D', [ref]$id) -or
                $id -eq [guid]::Empty -or -not $Seen.Add($id) -or $recordType -lt 0 -or
                $operation -cnotmatch '\A[A-Za-z][A-Za-z0-9_. \u2013-]{0,127}\z' -or
                -not [datetime]::TryParseExact($row.GetProperty('creationDate').GetString(),
                    "yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$created)) {
                throw 'Unexpected audit record.'
            }
            [pscustomobject]@{
                PSTypeName = 'PurviewPortal.AuditSearchEvent'
                JobId = $Job.JobId
                RecordId = $id
                CreationDateUtc = $created
                Operation = $operation
                RecordType = $recordType
            }
        }
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw [System.IO.InvalidDataException]::new('Audit event results are incomplete or unsupported. No events were returned.')
    }
    finally {
        if ($document) { $document.Dispose() }
    }
    [pscustomobject]@{ Events = $events; Token = $token }
}
