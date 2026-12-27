function Get-PurviewAuditOverview {
    <#
    .SYNOPSIS
    Gets audit overview from Purview.

    .EXAMPLE
    Get-PurviewAuditOverview

    Returns audit configuration and a summary of recent searches.
    #>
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
        UnifiedAuditLogEnabled        = $true -eq (ConvertFrom-PurviewBooleanValue $config.UnifiedAuditLogIngestionEnabled)
        UnifiedAuditLogFirstOptInDate = $config.UnifiedAuditLogFirstOptInDate
        SearchTotalCount              = $searchResult.TotalCount
        SearchCurrentPageResultCount  = $searchResult.CurrentPageResultCount
        SearchPageSize                = $searchResult.PageSize
        SearchHasMorePages            = $true -eq (ConvertFrom-PurviewBooleanValue $searchResult.HasMorePages)
        SearchSummary                 = $searchSummary
        SearchResult                  = $searchResult
        Config                        = $config
    }
}
