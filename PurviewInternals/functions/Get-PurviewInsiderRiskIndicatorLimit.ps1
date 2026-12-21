function Get-PurviewInsiderRiskIndicatorLimit {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskIndicatorLimit' -Headers $headers -TenantId $resolvedTenantId
    $variantLimits = if ($response.PSObject.Properties['variantLimits']) { $response.variantLimits } else { $null }

    return [pscustomobject][ordered]@{
        TenantId                 = $resolvedTenantId
        VariantOverallLimit      = if ($null -ne $variantLimits -and $variantLimits.PSObject.Properties['overallDefLimit']) { [int]$variantLimits.overallDefLimit } else { $null }
        VariantPerIndicatorLimit = if ($null -ne $variantLimits -and $variantLimits.PSObject.Properties['maxDefLimitPerIndicator']) { [int]$variantLimits.maxDefLimitPerIndicator } else { $null }
        Raw                      = $response
    }
}
