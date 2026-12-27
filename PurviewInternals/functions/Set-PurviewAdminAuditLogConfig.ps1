function Set-PurviewAdminAuditLogConfig {
    <#
    .SYNOPSIS
    Updates the Exchange administrator and unified audit log configuration.

    .PARAMETER UnifiedAuditLogIngestionEnabled
    Whether unified audit log ingestion is enabled.

    .PARAMETER AdminAuditLogEnabled
    Whether Exchange administrator audit logging is enabled.

    .PARAMETER AdminAuditLogAgeLimit
    The retention age limit for administrator audit log entries.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AdminAuditLogConfig. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the unique configuration record after verifying the supplied settings against Get-AdminAuditLogConfig.

    .EXAMPLE
    Set-PurviewAdminAuditLogConfig -UnifiedAuditLogIngestionEnabled $true -WhatIf

    Previews the change to the admin audit log configuration without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [bool]$UnifiedAuditLogIngestionEnabled,

        [bool]$AdminAuditLogEnabled,

        [string]$AdminAuditLogAgeLimit,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'Guid', 'Id', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'ExcludeServiceTypeHeader'
    if ($parameters.psbase.Count -eq 0) {
        throw 'Specify at least one update parameter.'
    }

    if ($PSCmdlet.ShouldProcess('Exchange audit log configuration', 'Update audit settings')) {
        $change = @{
            CmdletName              = 'Set-AdminAuditLogConfig'
            Parameters              = $parameters
            RefererPath             = '/audit'
            ClientPage              = 'Audit'
            UseExchangeAdmin        = $true
            TenantId                = $TenantId
            ConnectionGuard         = $connectionGuard
            PassThru                = $PassThru
            ReadbackCmdlet          = 'Get-AdminAuditLogConfig'
            ReadbackAuditConfig = $true
        }
        Invoke-PurviewComplianceAdminChange @change
    }
}
