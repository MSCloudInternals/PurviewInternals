function Remove-PurviewRetentionPolicy {
    <#
    .SYNOPSIS
    Removes a Purview retention policy.

    .DESCRIPTION
    Runs Remove-RetentionCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the retention policy.

    .PARAMETER InputObject
    A single retention policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Get-PurviewRetentionPolicy | Where-Object Name -EQ 'Finance retention' | Remove-PurviewRetentionPolicy -WhatIf

    Previews the matching policy. Failed responses and duplicate targets stop the batch before removal.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [switch]$ForceDeletion,

        [string]$TenantId
    )

    begin {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId', 'PolicyGuid' -ValidateRetentionIdentity
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($ForceDeletion) {
                $parameters.ForceDeletion = $true
            }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview retention policy')) {
                $change = @{
                    CmdletName         = 'Remove-RetentionCompliancePolicy'
                    Parameters         = $parameters
                    RefererPath        = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                    ClientPage         = 'datalifecyclemanagementretentionpolicies@mip'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
