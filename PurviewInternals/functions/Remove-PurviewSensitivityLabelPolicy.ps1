function Remove-PurviewSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Removes a Purview sensitivity label policy.

    .DESCRIPTION
    Runs Remove-LabelPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the sensitivity label policy.

    .PARAMETER InputObject
    A single sensitivity label policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Remove-PurviewSensitivityLabelPolicy -Identity 'Publish finance labels' -WhatIf

    Previews removal of the sensitivity label policy without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId', 'LabelPolicyId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview sensitivity label policy')) {
                $change = @{
                    CmdletName         = 'Remove-LabelPolicy'
                    Parameters         = $parameters
                    RefererPath        = '/informationprotection/labelpolicies'
                    ClientPage         = 'informationprotectionlabelpolicies@mip'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
