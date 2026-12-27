function Get-PurviewEndpointDlpAdvancedClassificationSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP advanced classification settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpAdvancedClassificationSetting | Select-Object Enabled, BandwidthLimitEnabled, DailyBandwidthLimitInMb

    Checks the daily classification bandwidth cap and whether it is enforced.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return ConvertTo-PurviewEndpointDlpAdvancedClassificationSetting -EndpointSettings $endpointSettings
}
