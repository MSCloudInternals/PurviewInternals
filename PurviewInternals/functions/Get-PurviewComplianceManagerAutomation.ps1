function Get-PurviewComplianceManagerAutomation {
    <#
    .SYNOPSIS
    Gets Compliance Manager automations from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerAutomation

    Lists the automation settings available to Compliance Manager.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerAutomationData' -TenantId $TenantId
}
