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

    if (-not $EventGuard) {
        $Session = $script:purviewPortalSession
        $historyGuard = Get-PurviewConnectionRevisionGuard
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $token = ''
    $job = $null
    for ($number = 1; $number -le $MaxPages; $number++) {
        try {
            $page = Get-PurviewAuditSearchResult -TenantId $TenantId -PageSize $PageSize -ContinuationToken $token -RedactFailedJobErrors -ErrorAction Stop -Debug:$false -Verbose:$false
            if (-not $EventGuard) {
                Assert-PurviewConnectionNotDisconnected @historyGuard -AfterDispatch
                if (-not [object]::ReferenceEquals($Session, $script:purviewPortalSession)) { throw 'Audit history session changed.' }
            }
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
