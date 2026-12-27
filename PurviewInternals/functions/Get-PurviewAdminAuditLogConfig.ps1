function Get-PurviewAdminAuditLogConfig {
    <#
    .SYNOPSIS
    Gets admin audit log configuration from Purview.

    .EXAMPLE
    Get-PurviewAdminAuditLogConfig | Select-Object AdminAuditLogEnabled, UnifiedAuditLogIngestionEnabled

    Compares administrator auditing with unified audit log ingestion.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    return Invoke-PurviewRegisteredRoute -Name 'GetAdminAuditLogConfig' -Headers (Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId) -TenantId $TenantId
}
