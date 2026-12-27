function Get-PurviewInsiderRiskPolicy {
    <#
    .SYNOPSIS
    Gets Insider Risk policies from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskPolicy -Raw

    Returns the source envelope so you can inspect LastPage and TotalResultCount before treating the list as complete.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskPolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetInsiderRiskPolicy'
}
