function Get-PurviewAuditSearchResult {
    <#
    .SYNOPSIS
    Gets one page of Purview audit search history.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it for the first page.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [string]$ContinuationToken = ''
    )

    $headers = Get-PurviewAuditPageHeader -TenantId $TenantId -IncludeAcceptedStatusCode
    $headers['x-ms-continuationtoken'] = $ContinuationToken

    $session = $script:purviewPortalSession
    try {
        $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId
    }
    finally {
        # Invoke-WebRequest copies per-request headers into the reusable web session.
        if ($session -and $ContinuationToken) {
            $null = $session.Headers.Remove('x-ms-continuationtoken')
        }
    }
    $records = @($response.pageResult | Where-Object { $null -ne $_ })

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
        Records                 = $records
        Raw                     = $response
    }
}
