function Get-PurviewInformationProtectionTenantInfo {
    <#
    .SYNOPSIS
    Gets information protection tenant info from Purview.

    .EXAMPLE
    Get-PurviewInformationProtectionTenantInfo

    Reports tenant information used by the information protection service.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetInformationProtectionTenantInfo' -TenantId $TenantId
}
