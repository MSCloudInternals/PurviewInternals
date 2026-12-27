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
    Reads the policy again and checks the requested Enabled, Comment and location
    changes. Use the location names or immutable identifiers returned by the service.
    Extra fields in AdditionalParameters are forwarded without state comparison.
    If readback fails, inspect the policy before attempting another update.

    .EXAMPLE
    Set-PurviewRetentionPolicy -Identity 'Finance retention' -Enabled $true -WhatIf

    Previews enabling the policy. On an approved update, PassThru retries readback and fails if the requested state cannot be confirmed.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId', 'PolicyGuid' -ValidateRetentionIdentity -IncludeSourceField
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
                    ReadbackRetentionPolicy = $true
                    ReadbackIdentity       = $targetIdentity
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                    ResourceIdProperty     = 'PolicyId', 'PolicyGuid'
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
