function Get-PurviewInsiderRiskTenantStatus {
    <#
    .SYNOPSIS
    Gets Insider Risk tenant status from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskTenantStatus

    Returns the current Insider Risk tenant status for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskTenantStatus' -Headers $headers -TenantId $resolvedTenantId

    return [pscustomobject][ordered]@{
        TenantId                  = $resolvedTenantId
        IsComplianceOnboarded     = $true -eq (ConvertFrom-PurviewBooleanValue $response.isComplianceOnboarded)
        IsMdatpOnboarded          = $true -eq (ConvertFrom-PurviewBooleanValue $response.isMdatpOnboarded)
        IsComplianceAlertsSharing = $true -eq (ConvertFrom-PurviewBooleanValue $response.complianceAlertsSharing)
        SupportedMachineCount     = ConvertFrom-PurviewIntegerValue $response.supportedMachinesCount
        TotalMachineCount         = ConvertFrom-PurviewIntegerValue $response.totalMachinesCount
        Raw                       = $response
    }
}
