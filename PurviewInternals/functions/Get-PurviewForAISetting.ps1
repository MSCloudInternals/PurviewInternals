function Get-PurviewForAISetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetPurviewForAISetting' -TenantId $TenantId
}
