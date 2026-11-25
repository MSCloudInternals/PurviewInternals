function Get-PurviewAuditSearchResult {
    <#
    .SYNOPSIS
    Gets one page or all remaining pages of Purview audit search history.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it for the first page.

    .PARAMETER All
    Retrieves all remaining pages. Records and RecordCount cover the combined
    pages, other page metadata describes the last response, and Raw is an array
    of the retrieved responses. This is not a point-in-time snapshot.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [string]$ContinuationToken = '',

        [switch]$All
    )

    $headers = Get-PurviewAuditPageHeader -TenantId $TenantId -IncludeAcceptedStatusCode
    $records = [System.Collections.Generic.List[object]]::new()
    $pages = [System.Collections.Generic.List[object]]::new()
    $seenTokens = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (-not [string]::IsNullOrWhiteSpace($ContinuationToken)) {
        $null = $seenTokens.Add($ContinuationToken)
    }
    do {
        $headers['x-ms-continuationtoken'] = $ContinuationToken
        $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId
        if ($All -and ($null -eq $response -or -not $response.PSObject.Properties['pageResult'])) {
            throw 'The audit search response did not contain the expected pageResult envelope.'
        }
        $pages.Add($response)
        foreach ($record in @($response.pageResult | Where-Object { $null -ne $_ })) {
            $records.Add($record)
        }
        $ContinuationToken = [string]$response.continuationToken
        if (-not $All -or [string]::IsNullOrWhiteSpace($ContinuationToken)) {
            break
        }
        if (-not $seenTokens.Add($ContinuationToken)) {
            throw 'Audit pagination returned a repeated continuation token; refusing to return incomplete results.'
        }
    } while ($true)

    return [pscustomobject]@{
        RecordCount             = $records.Count
        TotalCount              = [int]$response.totalCount
        PageNumber              = [int]$response.pageNumber
        TotalPages              = [int]$response.totalPages
        PageSize                = [int]$response.pageSize
        CurrentPageResultCount  = if ($null -ne $response.currentPageResultCount) { [int]$response.currentPageResultCount } else { $records.Count }
        ResultIndexOffset       = [int]$response.resultIndexOffset
        HasMorePages            = -not [string]::IsNullOrWhiteSpace([string]$response.continuationToken)
        ContinuationToken       = $response.continuationToken
        AuditSearchRequestMetadata = $response.auditSearchRequestMetadata
        Records                 = $records.ToArray()
        Raw                     = if ($All) { ,$pages.ToArray() } else { $response }
    }
}
