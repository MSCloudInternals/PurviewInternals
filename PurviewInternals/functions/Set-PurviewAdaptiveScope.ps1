function Set-PurviewAdaptiveScope {
    <#
    .SYNOPSIS
    Updates a Purview adaptive scope.

    .DESCRIPTION
    Runs Set-AdaptiveScope through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the adaptive scope.

    .PARAMETER InputObject
    A single adaptive scope record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AdaptiveScope. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    Set-PurviewAdaptiveScope -Identity 'Finance employees' -Description 'Reviewed by Finance' -WhatIf

    Previews the change to the adaptive scope without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Identity')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [object]$InputObject,

        [string]$RawQuery,

        [string]$Description,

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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'ScopeId' -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterMap @{ Description = 'Comment' }
        $parameters.Remove('Identity')
        if ($parameters.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $targetParameters = $parameters.Clone()
            $targetParameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview adaptive scope')) {
                $change = @{
                    CmdletName             = 'Set-AdaptiveScope'
                    Parameters             = $targetParameters
                    RefererPath            = '/settings/adaptivescope'
                    ClientPage             = 'adaptivescope@permission'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackCmdlet         = 'Get-AdaptiveScope'
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                    ResourceIdProperty     = 'ScopeId'
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
