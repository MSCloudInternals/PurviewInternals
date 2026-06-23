function Get-PurviewForAISetting {
    [CmdletBinding()]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetPurviewForAISetting' -TenantId $TenantId
}
