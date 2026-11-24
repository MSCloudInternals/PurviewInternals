function Get-PurviewAuditSearchSummary {
    <#
    .SYNOPSIS
    Summarizes one page of Purview audit search history.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it to summarize the first page.

    .PARAMETER InputObject
    A page returned by Get-PurviewAuditSearchResult. Each input page is summarized
    locally, with no further Purview request.

    .EXAMPLE
    $page = Get-PurviewAuditSearchResult
    $page | Get-PurviewAuditSearchSummary
    #>
    [CmdletBinding(DefaultParameterSetName = 'Request', PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'Request', Position = 0)]
        [string]$TenantId,

        [Parameter(ParameterSetName = 'Request', Position = 1)]
        [string]$ContinuationToken,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'CapturedPage')]
        [object]$InputObject
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'CapturedPage') {
            $count = $InputObject.RecordCount
            if ($InputObject.Records -isnot [System.Collections.IList] -or
                ($count -isnot [int] -and $count -isnot [long]) -or $count -ne $InputObject.Records.Count) {
                $ErrorActionPreference = 'Stop'
                throw [System.Management.Automation.ErrorRecord]::new(
                    [ArgumentException]::new('Supply a page returned by Get-PurviewAuditSearchResult.'),
                    'PurviewAuditSearchPageInvalid', 'InvalidArgument', $null
                )
            }
            $searchResult = $InputObject
        }
        else {
            $searchResult = Get-PurviewAuditSearchResult @PSBoundParameters
        }

        ConvertTo-PurviewAuditSearchSummary -SearchResult $searchResult
    }
}
