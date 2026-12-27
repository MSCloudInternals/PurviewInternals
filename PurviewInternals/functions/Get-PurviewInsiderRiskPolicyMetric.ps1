function Get-PurviewInsiderRiskPolicyMetric {
    <#
    .SYNOPSIS
    Gets Insider Risk policy metrics from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskPolicyMetric

    Reports activity metrics for Insider Risk policies.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetInsiderRiskPolicyMetrics' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewProxyCollection -Response $response -Raw:$Raw
}
