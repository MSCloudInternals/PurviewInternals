function ConvertTo-PurviewAuditSearchSummary {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        $SearchResult
    )

    $records = @($SearchResult.Records | Where-Object { $null -ne $_ })
    $creationTimes = @(
        $records | ForEach-Object {
            if (-not [string]::IsNullOrWhiteSpace([string]$_.CreatedTimeUtc)) {
                [datetime]$_.CreatedTimeUtc
            } elseif ($_.PSObject.Properties['CreationTime'] -and -not [string]::IsNullOrWhiteSpace([string]$_.CreationTime)) {
                [datetime]$_.CreationTime
            } elseif ($_.PSObject.Properties['CreationDate'] -and -not [string]::IsNullOrWhiteSpace([string]$_.CreationDate)) {
                [datetime]$_.CreationDate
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
        HasMorePages            = [bool]$SearchResult.HasMorePages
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
