function Get-PurviewInsiderRiskTag {
    <#
    .SYNOPSIS
    Gets Insider Risk tags from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskTag | Select-Object -First 5

    Shows up to five Insider Risk tags visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskTag' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetInsiderRiskTag'
}
