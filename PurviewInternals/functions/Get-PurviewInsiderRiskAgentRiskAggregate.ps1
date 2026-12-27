function Get-PurviewInsiderRiskAgentRiskAggregate {
    <#
    .SYNOPSIS
    Gets Insider Risk agent risk aggregates from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskAgentRiskAggregate

    Returns the current Insider Risk agent risk aggregate for the connected tenant.
    #>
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
