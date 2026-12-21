function Get-PurviewComplianceManagerUserProfile {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerUserProfile' -TenantId $TenantId
}
