function Get-PurviewAdminAuditLogConfig {
    [CmdletBinding()]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAdminAuditLogConfig' -Headers (Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId) -TenantId $TenantId
}
