function Get-PurviewInsiderRiskTenantStatus {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskTenantStatus' -Headers $headers -TenantId $resolvedTenantId

    function ConvertTo-MachineCount {
        param($Value)

        $count = 0
        if (($Value -is [int] -or $Value -is [long] -or $Value -is [string]) -and
            [int]::TryParse([string]$Value, [ref]$count)) {
            return $count
        }
        return $null
    }

    return [pscustomobject][ordered]@{
        TenantId                  = $resolvedTenantId
        IsComplianceOnboarded     = [bool]$response.isComplianceOnboarded
        IsMdatpOnboarded          = [bool]$response.isMdatpOnboarded
        IsComplianceAlertsSharing = [bool]$response.complianceAlertsSharing
        SupportedMachineCount     = ConvertTo-MachineCount $response.supportedMachinesCount
        TotalMachineCount         = ConvertTo-MachineCount $response.totalMachinesCount
        Raw                       = $response
    }
}
