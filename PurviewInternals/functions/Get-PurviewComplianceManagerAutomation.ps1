function Get-PurviewComplianceManagerAutomation {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerAutomationData' -TenantId $TenantId
}
