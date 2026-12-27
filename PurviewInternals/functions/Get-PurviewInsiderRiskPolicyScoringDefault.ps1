function Get-PurviewInsiderRiskPolicyScoringDefault {
    <#
    .SYNOPSIS
    Gets Insider Risk policy scoring defaults from Purview.

    .EXAMPLE
    Get-PurviewInsiderRiskPolicyScoringDefault

    Lists default scoring settings by Insider Risk scenario.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Scenario,

        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewPageHeader -Page 'InsiderRisk' -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskPolicyScoringDefault' -Headers $headers -TenantId $resolvedTenantId
    $records = @(@($response.value) | ForEach-Object { ConvertTo-PurviewInsiderRiskPolicyScoringRecord -ScoringDefault $_ })

    if (-not [string]::IsNullOrWhiteSpace($Scenario)) {
        $records = @($records | Where-Object { $_.Scenario -like $Scenario })
    }

    return $records
}
