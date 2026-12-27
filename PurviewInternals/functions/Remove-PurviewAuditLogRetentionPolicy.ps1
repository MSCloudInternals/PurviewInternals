function Remove-PurviewAuditLogRetentionPolicy {
    <#
    .SYNOPSIS
    Removes a Purview unified audit log retention policy.

    .DESCRIPTION
    Runs Remove-UnifiedAuditLogRetentionPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the unified audit log retention policy.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewAuditLogRetentionPolicy -Identity 'Annual audit' -WhatIf

    Previews removal of the audit log retention policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview unified audit log retention policy')) {
                $change = @{
                    CmdletName      = 'Remove-UnifiedAuditLogRetentionPolicy'
                    Parameters      = $parameters
                    RefererPath     = '/audit/auditretentionpolicies'
                    ClientPage      = 'auditretentionpolicies@scc'
                    TenantId        = $TenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
