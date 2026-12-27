function Get-PurviewInformationProtectionTenantInfo {
    <#
    .SYNOPSIS
    Gets information protection tenant info from Purview.

    .EXAMPLE
    Get-PurviewInformationProtectionTenantInfo

    Returns the current information protection tenant info for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetInformationProtectionTenantInfo' -TenantId $TenantId
}
