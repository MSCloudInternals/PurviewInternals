function Get-PurviewInsiderRiskActivityAggregate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskActivityAggregate' -Headers $headers -TenantId $resolvedTenantId -PreserveJsonArray
    Assert-PurviewCollectionEnvelope -Response $response -Field 'sensitiveLabeledAggregates'
    if ($Raw) { return $response }

    [pscustomobject][ordered]@{
        TenantId   = $resolvedTenantId
        Aggregates = $response.sensitiveLabeledAggregates
        Count      = $response.sensitiveLabeledAggregates.Count
        Raw        = $response
    }
}
