function Get-PurviewRecommendedTask {
    <#
    .SYNOPSIS
    Gets recommended tasks from Purview.

    .EXAMPLE
    Get-PurviewRecommendedTask | Select-Object -First 5

    Lists up to five tasks recommended for the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRecommendedTasks' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
