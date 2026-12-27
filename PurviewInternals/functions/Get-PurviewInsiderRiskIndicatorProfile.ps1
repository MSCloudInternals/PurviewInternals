function Get-PurviewInsiderRiskIndicatorProfile {
    <#
    .SYNOPSIS
    Gets Insider Risk indicator profiles from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskIndicatorProfile | Select-Object -First 5

    Shows up to five Insider Risk indicator profiles visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskIndicatorProfiles' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetInsiderRiskIndicatorProfiles'
}
