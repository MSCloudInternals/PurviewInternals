function Get-PurviewEndpointDlpNetworkShareCoverageSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP network share coverage settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpNetworkShareCoverageSetting | Select-Object Enabled

    Checks whether endpoint controls extend to network shares.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled     = $endpointSettings.NetworkPathEnforcementEnabled
        Description = if ($endpointSettings.NetworkPathEnforcementEnabled) {
            'Endpoint DLP coverage for network shares and mapped network drives is enabled.'
        }
        else {
            'Endpoint DLP coverage for network shares and mapped network drives is disabled.'
        }
        RawSetting  = @($endpointSettings.SettingsByName['NetworkPathEnforcementEnabled'])[0]
    }
}
