function Get-PurviewAdminAuditLogConfig {
    <#
    .SYNOPSIS
    Gets admin audit log configuration from Purview.

    .EXAMPLE
    Get-PurviewAdminAuditLogConfig

    Returns the current admin audit log configuration for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAdminAuditLogConfig' -Headers (Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId) -TenantId $TenantId
}
