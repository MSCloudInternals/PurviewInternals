function Get-PurviewInsiderRiskAgentRiskAggregate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskAgentRiskAggregate' -Headers $headers -TenantId $resolvedTenantId -PreserveJsonArray
    Assert-PurviewCollectionEnvelope -Response $response -Field 'agentRiskLevelAggregates'
    if ($Raw) { return $response }

    [pscustomobject][ordered]@{
        TenantId   = $resolvedTenantId
        Aggregates = $response.agentRiskLevelAggregates
        Count      = $response.agentRiskLevelAggregates.Count
        Raw        = $response
    }
}
