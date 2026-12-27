function Get-PurviewComplianceManagerUserProfile {
    <#
    .SYNOPSIS
    Gets Compliance Manager user profiles from Purview.

    .EXAMPLE
    Get-PurviewComplianceManagerUserProfile | Select-Object -First 5

    Shows up to five Compliance Manager user profiles visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerUserProfile' -TenantId $TenantId
}
