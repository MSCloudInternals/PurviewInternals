function Get-PurviewAdminAuditLogConfig {
    [CmdletBinding()]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAdminAuditLogConfig' -Headers (Get-PurviewAuditPageHeader -TenantId $TenantId) -TenantId $TenantId
}
