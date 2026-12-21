function Get-PurviewAdminAuditLogConfig {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAdminAuditLogConfig' -Headers (Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId) -TenantId $TenantId
}
