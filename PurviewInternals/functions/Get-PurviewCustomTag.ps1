function Get-PurviewCustomTag {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetCustomTag' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetCustomTag'
}
