function Get-PurviewAuditOverview {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $config = Get-PurviewAdminAuditLogConfig -TenantId $TenantId
    $auditEnabled = Get-PurviewAuditStatus -TenantId $TenantId -ErrorAction Stop
    $searchResult = Get-PurviewAuditSearchResult -TenantId $TenantId
    $searchSummary = ConvertTo-PurviewAuditSearchSummary -SearchResult $searchResult

    return [pscustomobject]@{
        AuditEnabled                  = $auditEnabled
        UnifiedAuditLogEnabled        = [bool]$config.UnifiedAuditLogIngestionEnabled
        UnifiedAuditLogFirstOptInDate = $config.UnifiedAuditLogFirstOptInDate
        SearchTotalCount              = $searchResult.TotalCount
        SearchCurrentPageResultCount  = $searchResult.CurrentPageResultCount
        SearchPageSize                = $searchResult.PageSize
        SearchHasMorePages            = [bool]$searchResult.HasMorePages
        SearchSummary                 = $searchSummary
        SearchResult                  = $searchResult
        Config                        = $config
    }
}
