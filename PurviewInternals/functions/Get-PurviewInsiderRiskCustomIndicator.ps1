function Get-PurviewInsiderRiskCustomIndicator {
    <#
    .SYNOPSIS
    Gets Insider Risk custom indicators from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskCustomIndicator -Name 'After-hours download'

    Returns matching Insider Risk custom indicators for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name,

        [switch]$DeletedOnly,

        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskCustomIndicator' -Headers $headers -TenantId $resolvedTenantId
    $records = @(@($response.value) | ForEach-Object { ConvertTo-PurviewInsiderRiskCustomIndicatorRecord -Indicator $_ })

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $records = @($records | Where-Object { $_.Name -like $Name })
    }

    if ($DeletedOnly) {
        $records = @($records | Where-Object { $_.IsDeleted })
    }

    return $records
}
