function Get-PurviewInsiderRiskPolicyScoringDefault {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Scenario,

        [string]$TenantId
    )

    $resolvedTenantId = Resolve-PurviewInsiderRiskTenantId -RequestedTenantId $TenantId
    $headers = Get-PurviewInsiderRiskPageHeader -TenantId $resolvedTenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskPolicyScoringDefault' -Headers $headers -TenantId $resolvedTenantId
    $records = @(@($response.value) | ForEach-Object { ConvertTo-PurviewInsiderRiskPolicyScoringRecord -ScoringDefault $_ })

    if (-not [string]::IsNullOrWhiteSpace($Scenario)) {
        $records = @($records | Where-Object { $_.Scenario -like $Scenario })
    }

    return $records
}
