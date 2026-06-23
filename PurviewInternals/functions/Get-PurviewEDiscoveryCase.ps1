function Get-PurviewEDiscoveryCase {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/ediscovery' -ClientPage '/settings/application-settings/ediscovery'
    $response = Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryCase' -Headers $headers -TenantId $TenantId

    if ($response -and $response.PSObject.Properties['value']) {
        return @($response.value)
    }

    return @($response)
}
