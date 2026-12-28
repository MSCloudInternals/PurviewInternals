function Set-PurviewRetentionRule {
    <#
    .SYNOPSIS
    Updates a Purview retention rule.

    .DESCRIPTION
    Runs Set-RetentionComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the retention rule.

    .PARAMETER InputObject
    A single retention rule record or a response envelope containing records.
    Policy-scoped records require an assigned rule identifier.
    Pipe multiple records as separate pipeline items.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-RetentionComplianceRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    Set-PurviewRetentionRule -Identity 'Finance retention rule' -Comment 'Reviewed by Finance' -WhatIf

    Previews the change to the retention rule without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [string]$Comment,

        [string]$RetentionDuration,

        [ValidateSet('Keep', 'Delete', 'KeepAndDelete')]
        [string]$RetentionComplianceAction,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PolicyOwnedRule -PreferAssignedGuid -ValidatePolicyOwnership -ValidateRetentionIdentity -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $parameters.Remove('Identity')
        if ($parameters.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $targetParameters = $parameters.Clone()
            $targetParameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview retention rule')) {
                $change = @{
                    CmdletName                = 'Set-RetentionComplianceRule'
                    Parameters                = $targetParameters
                    RefererPath               = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                    ClientPage                = 'datalifecyclemanagementretentionpolicies@mip'
                    TenantId                  = $TenantId
                    ConnectionGuard           = $connectionGuard
                    PassThru                  = $PassThru
                    ReadbackCmdlet            = 'Get-RetentionComplianceRule'
                    ReadbackIdentity          = $targetIdentity
                    ReadbackIdentitySource    = $target.SourceField
                    ReadbackAssignedGuids     = $target.AssignedGuids
                    ReadbackPolicyIdentifiers = $target.PolicyIdentifiers
                    PolicyOwnedRule           = $true
                    ResourceIdProperty        = 'RuleId'
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
