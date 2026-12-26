function Get-PurviewInsiderRiskIndicatorLimit {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskIndicatorLimit' -Headers $headers -TenantId $resolvedTenantId
    $variantLimits = $response.variantLimits
    $overall = ConvertFrom-PurviewIntegerValue $variantLimits.overallDefLimit
    $perIndicator = ConvertFrom-PurviewIntegerValue $variantLimits.maxDefLimitPerIndicator

    # Missing limits are optional, but malformed values must fail the combined settings read.
    if (($null -ne $variantLimits.overallDefLimit -and $null -eq $overall) -or
        ($null -ne $variantLimits.maxDefLimitPerIndicator -and $null -eq $perIndicator)) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Purview returned an invalid Insider Risk indicator limit.'),
            'PurviewInsiderRiskIndicatorLimitResponseInvalid', 'InvalidData', $null
        )
    }

    return [pscustomobject][ordered]@{
        TenantId                 = $resolvedTenantId
        VariantOverallLimit      = $overall
        VariantPerIndicatorLimit = $perIndicator
        Raw                      = $response
    }
}
