function New-PurviewAuditLogRetentionPolicy {
    <#
    .SYNOPSIS
    Creates a Purview unified audit log retention policy.

    .DESCRIPTION
    Runs New-UnifiedAuditLogRetentionPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-UnifiedAuditLogRetentionPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewAuditLogRetentionPolicy -Name 'Annual audit' -RetentionDuration 'TwelveMonths' -WhatIf

    Previews creation of the audit log retention policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RetentionDuration,

        [string[]]$RecordTypes,

        [string[]]$Operations,

        [string[]]$UserIds,

        [Nullable[int]]$Priority,

        [string]$Description,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank unified audit log retention policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview unified audit log retention policy')) {
            $change = @{
                CmdletName           = 'New-UnifiedAuditLogRetentionPolicy'
                Parameters           = $parameters
                RefererPath          = '/audit/auditretentionpolicies'
                ClientPage           = 'auditretentionpolicies@scc'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewAuditLogRetentionPolicy'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'PolicyId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
