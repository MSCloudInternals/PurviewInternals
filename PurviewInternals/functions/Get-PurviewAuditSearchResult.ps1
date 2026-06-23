function Get-PurviewAuditSearchResult {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewAuditPageHeader -TenantId $TenantId -IncludeAcceptedStatusCode
    $headers['x-ms-continuationtoken'] = ''

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId
    $records = @($response.pageResult)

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
        Records                 = $records
        Raw                     = $response
    }
}
