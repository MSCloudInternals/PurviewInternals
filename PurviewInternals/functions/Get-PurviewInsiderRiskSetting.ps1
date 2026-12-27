function Get-PurviewInsiderRiskSetting {
    <#
    .SYNOPSIS
    Gets Insider Risk settings from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskSetting -Detailed

    Includes the additional Insider Risk configuration reads.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Detailed,

        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $tenantStatus = Get-PurviewInsiderRiskTenantStatus -TenantId $resolvedTenantId
    $cloudAppStatus = Get-PurviewInsiderRiskCloudAppStatus -TenantId $resolvedTenantId
    $indicatorLimits = Get-PurviewInsiderRiskIndicatorLimit -TenantId $resolvedTenantId
    $customIndicators = @(Get-PurviewInsiderRiskCustomIndicator -TenantId $resolvedTenantId)
    $policies = @(Get-PurviewInsiderRiskPolicy -TenantId $resolvedTenantId)
    $scoringDefaults = @()
    $scoringDefaultCount = $null

    if ($Detailed) {
        $scoringDefaults = @(Get-PurviewInsiderRiskPolicyScoringDefault -TenantId $resolvedTenantId)
        $scoringDefaultCount = $scoringDefaults.Count
    }

    $output = [pscustomobject][ordered]@{
        TenantId                     = $resolvedTenantId
        PolicyCount                  = @($policies).Count
        CustomIndicatorCount         = @($customIndicators).Count
        IsComplianceOnboarded        = $tenantStatus.IsComplianceOnboarded
        IsMdatpOnboarded             = $tenantStatus.IsMdatpOnboarded
        IsMcasEnabled                = $cloudAppStatus.IsMcasEnabled
        IsComplianceAlertsSharing    = $tenantStatus.IsComplianceAlertsSharing
        SupportedMachineCount        = $tenantStatus.SupportedMachineCount
        TotalMachineCount            = $tenantStatus.TotalMachineCount
        IndicatorVariantOverallLimit = $indicatorLimits.VariantOverallLimit
        IndicatorVariantPerLimit     = $indicatorLimits.VariantPerIndicatorLimit
        ScoringDefaultCount          = $scoringDefaultCount
        Policies                     = $policies
        CustomIndicators             = $customIndicators
        Raw                          = [pscustomobject]@{
            TenantStatus     = $tenantStatus.Raw
            McasEnabled      = $cloudAppStatus.Raw
            IndicatorLimits  = $indicatorLimits.Raw
            Policies         = $policies
            CustomIndicators = @($customIndicators | ForEach-Object { $_.Raw })
        }
    }

    if ($Detailed) {
        $output | Add-Member -NotePropertyName ScoringDefaults -NotePropertyValue $scoringDefaults
        $output.Raw | Add-Member -NotePropertyName ScoringDefaults -NotePropertyValue (@($scoringDefaults | ForEach-Object { $_.Raw }))
    }

    return $output
}
