function Get-PurviewInsiderRiskPolicyMetric {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskPolicyMetrics' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
