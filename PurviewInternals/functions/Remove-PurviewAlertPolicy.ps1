function Remove-PurviewAlertPolicy {
    <#
    .SYNOPSIS
    Removes a Purview alert policy.

    .DESCRIPTION
    Runs Remove-ProtectionAlert through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the alert policy.

    .PARAMETER InputObject
    A single alert policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Remove-PurviewAlertPolicy -Identity 'Bulk downloads' -WhatIf

    Previews removal of the alert policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview alert policy')) {
                $change = @{
                    CmdletName         = 'Remove-ProtectionAlert'
                    Parameters         = $parameters
                    RefererPath        = '/alerts/policies'
                    ClientPage         = 'alertpolicies@scc'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
