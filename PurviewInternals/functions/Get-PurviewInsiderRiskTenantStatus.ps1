function Get-PurviewInsiderRiskTenantStatus {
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
        IsComplianceOnboarded     = [bool]$response.isComplianceOnboarded
        IsMdatpOnboarded          = [bool]$response.isMdatpOnboarded
        IsComplianceAlertsSharing = [bool]$response.complianceAlertsSharing
        SupportedMachineCount     = if ($response.PSObject.Properties['supportedMachinesCount']) { [int]$response.supportedMachinesCount } else { $null }
        TotalMachineCount         = if ($response.PSObject.Properties['totalMachinesCount']) { [int]$response.totalMachinesCount } else { $null }
        Raw                       = $response
    }
}
