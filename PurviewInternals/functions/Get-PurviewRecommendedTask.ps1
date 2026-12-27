function Get-PurviewRecommendedTask {
    <#
    .SYNOPSIS
    Gets recommended tasks from Purview.

    .EXAMPLE
    Get-PurviewRecommendedTask

    Returns the current recommended task for the connected tenant.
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
