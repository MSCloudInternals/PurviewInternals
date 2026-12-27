function Get-PurviewDispositionStatistic {
    <#
    .SYNOPSIS
    Gets disposition statistics from Purview.

    .EXAMPLE
    Get-PurviewDispositionStatistic

    Summarizes disposition review activity for records management.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDispositionStatistics' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetDispositionStatistics'
}
