function Get-PurviewAuditStatus {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$TenantId
    )

    return [bool](Invoke-PurviewRegisteredRoute -Name 'GetAuditEnabled' -Headers (Get-PurviewAuditPageHeader -TenantId $TenantId) -TenantId $TenantId)
}
