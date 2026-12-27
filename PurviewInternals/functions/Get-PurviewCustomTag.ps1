function Get-PurviewCustomTag {
    <#
    .SYNOPSIS
    Gets custom tags from Purview.

    .EXAMPLE
    Get-PurviewCustomTag | Select-Object -First 5

    Shows up to five custom tags visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetCustomTag' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetCustomTag'
}
