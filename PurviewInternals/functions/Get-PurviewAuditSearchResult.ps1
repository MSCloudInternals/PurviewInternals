function Get-PurviewAuditSearchResult {
    <#
    .SYNOPSIS
    Retrieves a page of audit results or combines all remaining pages.
    .PARAMETER ContinuationToken
    Resumes from the opaque token returned by a previous result.
    .PARAMETER All
    Follows continuation tokens and combines Records. Page metadata describes
    the last retrieved page; Raw contains every response when All is specified.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [string]$ContinuationToken,

        [switch]$All
    )

    $headers = Get-PurviewAuditPageHeader -TenantId $TenantId -IncludeAcceptedStatusCode
    $records = [System.Collections.Generic.List[object]]::new()
    $pages = [System.Collections.Generic.List[object]]::new()
    $seenTokens = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    if (-not [string]::IsNullOrWhiteSpace($ContinuationToken)) {
        $null = $seenTokens.Add($ContinuationToken)
    }

    do {
        $headers['x-ms-continuationtoken'] = $ContinuationToken
        $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId
        if ($null -eq $response -or -not $response.PSObject.Properties['pageResult']) {
            throw 'The audit search response did not contain the expected pageResult envelope.'
        }
        $pages.Add($response)
        foreach ($record in @($response.pageResult)) {
            if ($null -ne $record) {
                $records.Add($record)
            }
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
        CurrentPageResultCount  = [int]$response.currentPageResultCount
        ResultIndexOffset       = [int]$response.resultIndexOffset
        HasMorePages            = -not [string]::IsNullOrWhiteSpace([string]$response.continuationToken)
        ContinuationToken       = $response.continuationToken
        AuditSearchRequestMetadata = $response.auditSearchRequestMetadata
        Records                 = $records.ToArray()
        Raw                     = if ($All) { ,$pages.ToArray() } else { $response }
    }
}
