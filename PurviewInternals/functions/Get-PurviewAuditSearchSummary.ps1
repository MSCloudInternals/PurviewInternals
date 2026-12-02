function Get-PurviewAuditSearchSummary {
    <#
    .SYNOPSIS
    Summarizes one page of Purview audit search history.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it to summarize the first page.

    .PARAMETER PageSize
    The requested number of rows per page. Defaults to 150. Use the same size
    as the preceding page when supplying its continuation token.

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

        [Parameter(ParameterSetName = 'Request')]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$PageSize,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'CapturedPage')]
        [object]$InputObject
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'CapturedPage') {
            $records = $InputObject.Records
            $count = $InputObject.RecordCount
            $validPage = $records -is [System.Collections.IList] -and
                ($count -is [int] -or $count -is [long]) -and $count -eq $records.Count
            if ($validPage) {
                foreach ($record in $records) {
                    if ($record -isnot [System.Management.Automation.PSCustomObject]) {
                        $validPage = $false
                        break
                    }
                }
            }

            if (-not $validPage) {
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
