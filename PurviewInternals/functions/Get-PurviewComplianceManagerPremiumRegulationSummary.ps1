function Get-PurviewComplianceManagerPremiumRegulationSummary {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerPremiumRegulationSummary' -TenantId $TenantId -PreserveJsonArray
}
