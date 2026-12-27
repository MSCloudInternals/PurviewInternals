function Remove-PurviewRetentionLabel {
    <#
    .SYNOPSIS
    Removes a Purview retention label.

    .DESCRIPTION
    Runs Remove-ComplianceTag through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the retention label.

    .PARAMETER InputObject
    A single retention label record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Remove-PurviewRetentionLabel -Identity 'Invoices' -WhatIf

    Previews removal of the retention label without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'TagId', 'ComplianceTagId', 'LabelId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview retention label')) {
                $change = @{
                    CmdletName         = 'Remove-ComplianceTag'
                    Parameters         = $parameters
                    RefererPath        = '/datalifecyclemanagement/microsoft365/labels'
                    ClientPage         = 'datalifecyclemanagementlabels@mip'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
