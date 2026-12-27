function Remove-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Removes a Purview auto-sensitivity label policy.

    .DESCRIPTION
    Runs Remove-AutoSensitivityLabelPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the auto-sensitivity label policy.

    .PARAMETER InputObject
    A single auto-sensitivity label policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Remove-PurviewAutoSensitivityLabelPolicy -Identity 'Classify invoices' -WhatIf

    Previews removal of the auto-labeling policy without writing changes.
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
        $expectedTenantId = [string](Resolve-PurviewSessionTenantId)
        $connectionGuard = @{
            Epoch              = $disconnectEpoch
            ConnectionRevision = $connectionRevision
            ConnectionTenantId = $expectedTenantId
        }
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
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview auto-sensitivity label policy')) {
                $change = @{
                    CmdletName         = 'Remove-AutoSensitivityLabelPolicy'
                    Parameters         = $parameters
                    RefererPath        = '/informationprotection/autosensitivitylabeling'
                    ClientPage         = 'autosensitivitylabeling@mip'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
