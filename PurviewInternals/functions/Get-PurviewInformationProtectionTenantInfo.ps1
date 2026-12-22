function Get-PurviewInformationProtectionTenantInfo {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetInformationProtectionTenantInfo' -TenantId $TenantId
}
