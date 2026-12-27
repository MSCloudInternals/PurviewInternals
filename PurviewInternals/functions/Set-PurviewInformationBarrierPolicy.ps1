function Set-PurviewInformationBarrierPolicy {
    <#
    .SYNOPSIS
    Updates a Purview information barrier policy.

    .DESCRIPTION
    Runs Set-InformationBarrierPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the information barrier policy.

    .PARAMETER InputObject
    A single information barrier policy record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-InformationBarrierPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    Set-PurviewInformationBarrierPolicy -Identity 'Separate departments' -State Inactive -WhatIf

    Previews the change to the information barrier policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [ValidateSet('Active', 'Inactive')]
        [string]$State,

        [string[]]$SegmentsAllowed,

        [string[]]$SegmentsBlocked,

        [Nullable[bool]]$ModerationAllowed,

        [switch]$Force,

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

        if ($PSBoundParameters.ContainsKey('SegmentsAllowed') -and $PSBoundParameters.ContainsKey('SegmentsBlocked')) {
            throw 'Specify either SegmentsAllowed or SegmentsBlocked.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $parameters.Remove('Identity')
        $parameters.Remove('Force')
        if ($parameters.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        if ($Force) {
            $parameters.Force = 'true'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $targetParameters = $parameters.Clone()
            $targetParameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview information barrier policy')) {
                $change = @{
                    CmdletName             = 'Set-InformationBarrierPolicy'
                    Parameters             = $targetParameters
                    RefererPath            = '/informationbarrier/policies'
                    ClientPage             = 'informationbarrierpoliciespurview@mip'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackCmdlet         = 'Get-InformationBarrierPolicy'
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
