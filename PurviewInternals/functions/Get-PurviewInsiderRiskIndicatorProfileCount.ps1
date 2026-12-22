function Get-PurviewInsiderRiskIndicatorProfileCount {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskIndicatorProfiles' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
