function Get-PurviewComplianceManagerPremiumRegulationSummary {
    <#
    .SYNOPSIS
    Gets Compliance Manager premium regulation summary from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerPremiumRegulationSummary

    Summarizes premium regulations available in Compliance Manager.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerPremiumRegulationSummary' -TenantId $TenantId -PreserveJsonArray
}
