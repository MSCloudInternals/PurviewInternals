function Set-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Updates a Purview auto-sensitivity label policy.

    .DESCRIPTION
    Runs Set-AutoSensitivityLabelPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the auto-sensitivity label policy.

    .PARAMETER InputObject
    A single auto-sensitivity label policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AutoSensitivityLabelPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    Set-PurviewAutoSensitivityLabelPolicy -Identity 'Classify invoices' -Comment 'Reviewed by Finance' -WhatIf

    Previews the change to the auto-labeling policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [ValidateSet('TestWithoutNotifications', 'TestWithNotifications', 'Enable', 'Disable')]
        [string]$Mode,

        [string]$Comment,

        [string[]]$AddExchangeLocation,

        [string[]]$RemoveExchangeLocation,

        [string[]]$AddSharePointLocation,

        [string[]]$RemoveSharePointLocation,

        [string[]]$AddOneDriveLocation,

        [string[]]$RemoveOneDriveLocation,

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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId' -IncludeSourceField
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
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview auto-sensitivity label policy')) {
                $change = @{
                    CmdletName             = 'Set-AutoSensitivityLabelPolicy'
                    Parameters             = $targetParameters
                    RefererPath            = '/informationprotection/autosensitivitylabeling'
                    ClientPage             = 'autosensitivitylabeling@mip'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackCmdlet         = 'Get-AutoSensitivityLabelPolicy'
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                    ResourceIdProperty     = 'PolicyId'
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
