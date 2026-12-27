function Get-PurviewMcasAppConnector {
    <#
    .SYNOPSIS
    Gets MCAS app connectors from Purview.

    .EXAMPLE
    Get-PurviewMcasAppConnector | Select-Object -First 5

    Shows up to five MCAS app connectors visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewMcasAppConnector' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    Assert-PurviewCollectionEnvelope -Response $response -Field 'data'
    if ($Raw) { return $response }

    [pscustomobject][ordered]@{
        Connectors = $response.data
        HasNext    = ConvertFrom-PurviewBooleanValue $response.hasNext
        Total      = ConvertFrom-PurviewIntegerValue $response.total
        Raw        = $response
    }
}
