function Set-PurviewRetentionPolicy {
    <#
    .SYNOPSIS
    Updates a Purview retention policy.

    .DESCRIPTION
    Runs Set-RetentionCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the retention policy.

    .PARAMETER InputObject
    A single retention policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-RetentionCompliancePolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.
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

        [Nullable[bool]]$Enabled,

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
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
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
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview retention policy')) {
                $change = @{
                    CmdletName             = 'Set-RetentionCompliancePolicy'
                    Parameters             = $targetParameters
                    RefererPath            = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                    ClientPage             = 'datalifecyclemanagementretentionpolicies@mip'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackCmdlet         = 'Get-RetentionCompliancePolicy'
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
