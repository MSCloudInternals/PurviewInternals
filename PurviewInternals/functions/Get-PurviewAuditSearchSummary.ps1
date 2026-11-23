function Get-PurviewAuditSearchSummary {
    <#
    .SYNOPSIS
    Summarizes one page of Purview audit search history.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it to summarize the first page.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [string]$ContinuationToken
    )

    $searchResult = Get-PurviewAuditSearchResult @PSBoundParameters
    return ConvertTo-PurviewAuditSearchSummary -SearchResult $searchResult
}
