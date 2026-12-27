function Get-PurviewAuditEventAggregate {
    <#
    .SYNOPSIS
    Groups search jobs from one page of Purview audit search history.

    .DESCRIPTION
    Reads search jobs from history. Counts and percentages describe that page.

    .PARAMETER By
    Groups by Operation, Workload, or User. User uses the search user when present.
    Operation and Workload use those fields when returned. Missing values are grouped
    under [Unknown].

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding history page for the same tenant.
    Omit it to aggregate the first page.

    .PARAMETER PageSize
    The requested number of rows per page. Defaults to 150. Use the same size
    as the preceding page when supplying its continuation token.

    .EXAMPLE
    Get-PurviewAuditEventAggregate -By Workload -Top 5

    Groups search jobs on the first history page by workload and shows the five largest groups.
    #>
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Position = 0)]
        [ValidateSet('Operation', 'Workload', 'User')]
        [string]$By = 'Operation',

        [Parameter(Position = 1)]
        [ValidateRange(1, 500)]
        [int]$Top = 10,

        [Parameter(Position = 2)]
        [string]$TenantId,

        [Parameter(Position = 3)]
        [string]$ContinuationToken = '',

        [ValidateRange(1, [int]::MaxValue)]
        [int]$PageSize
    )

    $searchParams = @{ TenantId = $TenantId; ContinuationToken = $ContinuationToken }
    if ($PSBoundParameters.ContainsKey('PageSize')) {
        $searchParams.PageSize = $PageSize
    }
    $searchResult = Get-PurviewAuditSearchResult @searchParams
    $records = if ($searchResult.PSObject.Properties['Records']) { @($searchResult.Records) } else { @() }

    $projectedRecords = foreach ($record in $records) {
        $value = '[Unknown]'
        switch ($By) {
            'Operation' {
                if ($record.PSObject.Properties['Operation'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Operation)) {
                    $value = [string]$record.Operation
                }
            }
            'Workload' {
                if ($record.PSObject.Properties['Workload'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Workload)) {
                    $value = [string]$record.Workload
                }
            }
            'User' {
                if ($record.PSObject.Properties['SearchUser'] -and -not [string]::IsNullOrWhiteSpace([string]$record.SearchUser)) {
                    $value = [string]$record.SearchUser
                } elseif ($record.PSObject.Properties['UserId'] -and -not [string]::IsNullOrWhiteSpace([string]$record.UserId)) {
                    $value = [string]$record.UserId
                } elseif ($record.PSObject.Properties['UserKey'] -and -not [string]::IsNullOrWhiteSpace([string]$record.UserKey)) {
                    $value = [string]$record.UserKey
                } elseif ($record.PSObject.Properties['Actor'] -and -not [string]::IsNullOrWhiteSpace([string]$record.Actor)) {
                    $value = [string]$record.Actor
                }
            }
        }

        [pscustomobject]@{
            AggregateValue = $value
            Record         = $record
        }
    }

    $grouped = @(
        $projectedRecords | Group-Object -Property AggregateValue | Sort-Object -Property @(
            @{ Expression = 'Count'; Descending = $true },
            @{ Expression = 'Name'; Descending = $false }
        ) | Select-Object -First $Top
    )

    return @(
        $grouped | ForEach-Object {
            [pscustomobject][ordered]@{
                GroupBy    = $By
                Value      = [string]$_.Name
                Count      = [int]$_.Count
                Percentage = if ($searchResult.RecordCount -gt 0) { [math]::Round(($_.Count / $searchResult.RecordCount) * 100, 2) } else { 0 }
                Raw        = @($_.Group | ForEach-Object { $_.Record })
            }
        }
    )
}
