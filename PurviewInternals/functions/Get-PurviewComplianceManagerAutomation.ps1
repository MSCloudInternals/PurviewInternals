function Get-PurviewComplianceManagerAutomation {
    <#
    .SYNOPSIS
    Gets Compliance Manager automations from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerAutomation

    Returns the current Compliance Manager automation for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerAutomationData' -TenantId $TenantId
}
