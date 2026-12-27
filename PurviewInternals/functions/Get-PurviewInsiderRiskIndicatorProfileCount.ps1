function Get-PurviewInsiderRiskIndicatorProfileCount {
    <#
    .SYNOPSIS
    Gets Insider Risk indicator profile count from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskIndicatorProfileCount

    Counts indicator profiles without enumerating their definitions.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskIndicatorProfiles' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
