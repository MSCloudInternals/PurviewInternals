function Get-PurviewAuditSearchJob {
    <#
    .SYNOPSIS
    Gets one existing audit search job by its history job ID.

    .DESCRIPTION
    Scans visible history through the terminal page to verify a unique match.
    Returns job metadata only. An incomplete scan, duplicate match or missing
    job raises a terminating error. This command does not read audit events.

    .PARAMETER JobId
    The jobId GUID from a Get-PurviewAuditSearchResult record. The separate
    requestId returned for the job is never used for matching.

    .PARAMETER TenantId
    Tenant to use for every history page.

    .PARAMETER PageSize
    Number of jobs to request per page. Defaults to 150.

    .PARAMETER MaxPages
    Maximum pages to read. Defaults to 10, with a limit of 100.

    .EXAMPLE
    Get-PurviewAuditSearchJob -JobId '11111111-1111-4111-8111-111111111111'
    #>
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object]$JobId,

        [string]$TenantId,

        [ValidateRange(1, 150)]
        [int]$PageSize = 150,

        [ValidateRange(1, 100)]
        [int]$MaxPages = 10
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
            $page = Get-PurviewAuditSearchResult -TenantId $TenantId -PageSize $PageSize -ContinuationToken $token -ErrorAction Stop -Debug:$false -Verbose:$false
        }
        catch {
            throw [System.IO.IOException]::new('Could not read audit search history. Check the connection and access, then retry from the first page.')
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
        $requestId -eq [guid]::Empty -or $requestId -eq $target) {
        throw [System.IO.InvalidDataException]::new('The audit search job lacks a valid distinct request ID.')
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
