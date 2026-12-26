function Get-PurviewMcasAppConnector {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewMcasAppConnector' -Headers $headers -TenantId $TenantId -PreserveJsonArray
    if ($response -is [array] -or $null -eq $response.data) {
        throw "Invalid Purview MCAS response. Expected a 'data' object or array."
    }
    $connectors = @($response.data)
    Assert-PurviewObjectCollection -Records $connectors -Field 'data'
    if ($Raw) { return $response }

    [pscustomobject][ordered]@{
        Connectors = $connectors
        HasNext    = ConvertFrom-PurviewBooleanValue $response.hasNext
        Total      = ConvertFrom-PurviewIntegerValue $response.total
        Raw        = $response
    }
}
