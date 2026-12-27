function Get-PurviewInsiderRiskActivityAggregate {
    <#
    .SYNOPSIS
    Gets Insider Risk activity aggregates from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskActivityAggregate | Select-Object Count

    Counts activity groups without displaying individual aggregate records.
    #>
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
