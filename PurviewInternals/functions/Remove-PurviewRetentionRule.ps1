function Remove-PurviewRetentionRule {
    <#
    .SYNOPSIS
    Removes a Purview retention rule.

    .DESCRIPTION
    Runs Remove-RetentionComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the retention rule.

    .PARAMETER InputObject
    A single retention rule record or a response envelope containing records.
    Policy-scoped records require an assigned rule identifier.
    Pipe multiple records as separate pipeline items.

    .EXAMPLE
    Get-PurviewRetentionRule -Identity 'Finance retention rule' | Remove-PurviewRetentionRule -WhatIf

    Previews removal of the matching rule. A malformed rule identity stops the pipeline before removal.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PolicyOwnedRule -PreferAssignedGuid -ValidatePolicyOwnership -ValidateRetentionIdentity
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview retention rule')) {
                $change = @{
                    CmdletName         = 'Remove-RetentionComplianceRule'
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
