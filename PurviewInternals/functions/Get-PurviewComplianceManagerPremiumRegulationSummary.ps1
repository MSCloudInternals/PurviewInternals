function Get-PurviewComplianceManagerPremiumRegulationSummary {
    <#
    .SYNOPSIS
    Gets Compliance Manager premium regulation summary from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerPremiumRegulationSummary

    Returns the current Compliance Manager premium regulation summary for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerPremiumRegulationSummary' -TenantId $TenantId -PreserveJsonArray
}
