function Get-PurviewInsiderRiskAgentRiskAggregate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskAgentRiskAggregate' -Headers $headers -TenantId $resolvedTenantId
    if ($Raw) { return $response }

    $aggregates = @($response.agentRiskLevelAggregates ?? @())
    Assert-PurviewObjectCollection -Records $aggregates -Field 'agentRiskLevelAggregates'
    [pscustomobject][ordered]@{
        TenantId   = $resolvedTenantId
        Aggregates = $aggregates
        Count      = $aggregates.Count
        Raw        = $response
    }
}
