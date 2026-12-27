function Set-PurviewAutoSensitivityLabelRule {
    <#
    .SYNOPSIS
    Updates a Purview auto-sensitivity label rule.

    .DESCRIPTION
    Runs Set-AutoSensitivityLabelRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the auto-sensitivity label rule.

    .PARAMETER InputObject
    A single auto-sensitivity label rule record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER ContentContainsSensitiveInformation
    Sensitive information conditions as JSON text, an object, or an array.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AutoSensitivityLabelRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    Set-PurviewAutoSensitivityLabelRule -Identity 'Invoice identifiers' -Comment 'Reviewed by Finance' -WhatIf

    Previews the change to the auto-labeling rule without writing changes.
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

        [object]$ContentContainsSensitiveInformation,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PolicyOwnedRule -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        $jsonParameter = if ($ContentContainsSensitiveInformation -is [string]) {
            'ContentContainsSensitiveInformation'
        }
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -JsonParameter $jsonParameter
        $parameters.Remove('Identity')
        if ($parameters.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $targetParameters = $parameters.Clone()
            $targetParameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview auto-sensitivity label rule')) {
                $change = @{
                    CmdletName                = 'Set-AutoSensitivityLabelRule'
                    Parameters                = $targetParameters
                    RefererPath               = '/informationprotection/autosensitivitylabeling'
                    ClientPage                = 'autosensitivitylabeling@mip'
                    TenantId                  = $TenantId
                    ConnectionGuard           = $connectionGuard
                    PassThru                  = $PassThru
                    ReadbackCmdlet            = 'Get-AutoSensitivityLabelRule'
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
