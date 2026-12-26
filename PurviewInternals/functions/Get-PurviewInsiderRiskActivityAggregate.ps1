function Get-PurviewInsiderRiskActivityAggregate {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskActivityAggregate' -Headers $headers -TenantId $resolvedTenantId
    if ($Raw) { return $response }

    $aggregates = @($response.sensitiveLabeledAggregates ?? @())
    Assert-PurviewObjectCollection -Records $aggregates -Field 'sensitiveLabeledAggregates'
    [pscustomobject][ordered]@{
        TenantId   = $resolvedTenantId
        Aggregates = $aggregates
        Count      = $aggregates.Count
        Raw        = $response
    }
}
