function Get-PurviewInsiderRiskCloudAppStatus {
    <#
    .SYNOPSIS
    Gets Insider Risk cloud app status from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskCloudAppStatus

    Returns the current Insider Risk cloud app status for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskMcasEnabled' -Headers $headers -TenantId $resolvedTenantId
    $isEnabled = $true -eq (ConvertFrom-PurviewBooleanValue $response.value)

    return [pscustomobject][ordered]@{
        TenantId                         = $resolvedTenantId
        Service                          = 'Microsoft Defender for Cloud Apps'
        IsEnabled                        = $isEnabled
        IsDefenderForCloudAppsEnabled    = $isEnabled
        IsMcasEnabled                    = $isEnabled
        Raw                              = $response
    }
}
