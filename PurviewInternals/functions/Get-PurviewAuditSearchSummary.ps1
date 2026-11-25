function Get-PurviewAuditSearchSummary {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$All
    )

    $searchResult = Get-PurviewAuditSearchResult -TenantId $TenantId -All:$All
    return ConvertTo-PurviewAuditSearchSummary -SearchResult $searchResult
}
