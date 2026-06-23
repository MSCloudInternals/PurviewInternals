function Get-PurviewAuditSearchSummary {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $searchResult = Get-PurviewAuditSearchResult -TenantId $TenantId
    return ConvertTo-PurviewAuditSearchSummary -SearchResult $searchResult
}
