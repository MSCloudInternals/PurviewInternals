function Remove-PurviewSensitivityLabel {
    <#
    .SYNOPSIS
    Removes a Purview sensitivity label.

    .DESCRIPTION
    Runs Remove-Label through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the sensitivity label.

    .PARAMETER InputObject
    A single sensitivity label record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Remove-PurviewSensitivityLabel -Identity 'Finance confidential' -WhatIf

    Previews removal of the sensitivity label without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'LabelId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview sensitivity label')) {
                $change = @{
                    CmdletName         = 'Remove-Label'
                    Parameters         = $parameters
                    RefererPath        = '/informationprotection/labels'
                    ClientPage         = 'informationprotectionlabels@mip'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
