function Get-PurviewAuditLogRetentionPolicy {
    <#
    .SYNOPSIS
    Lists unified audit log retention policies.

    .DESCRIPTION
    Runs Get-UnifiedAuditLogRetentionPolicy through the Purview Admin API. Filters match exact strings without regard to case.

    .PARAMETER Raw
    Returns the Admin API payload with its original envelope and array shape. Raw cannot be combined with filters.

    .EXAMPLE
    Get-PurviewAuditLogRetentionPolicy -Identity 'Annual audit'

    Looks up the audit log retention policy by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [string]$TenantId,

        [switch]$Raw
    )

    $read = @{
        CmdletName      = 'Get-UnifiedAuditLogRetentionPolicy'
        RefererPath     = '/audit/auditretentionpolicies'
        ClientPage      = 'auditretentionpolicies@scc'
        TenantId        = $TenantId
        Raw             = $Raw
        BoundParameters = $PSBoundParameters
        FilterProperties = [ordered]@{
            Identity = 'Identity', 'Name', 'DisplayName', 'UnrestrictedName', 'Guid', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id', 'PolicyId'
        }
    }
    Invoke-PurviewComplianceAdminRead @read
}
