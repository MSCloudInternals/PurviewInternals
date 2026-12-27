function Set-PurviewSupervisoryReviewPolicy {
    <#
    .SYNOPSIS
    Updates a Purview supervisory review policy.

    .DESCRIPTION
    Runs Set-SupervisoryReviewPolicyV2 through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the supervisory review policy.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-SupervisoryReviewPolicyV2. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewSupervisoryReviewPolicy -Identity 'Trade review' -Comment 'Reviewed by Finance' -WhatIf

    Previews the change to the supervisory review policy without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'ByName')]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$Comment,

        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) }, ErrorMessage = "Reviewer values must be nonblank.")]
        [string[]]$Reviewers,

        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) }, ErrorMessage = "Reviewer values must be nonblank.")]
        [string[]]$AddReviewers,

        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) }, ErrorMessage = "Reviewer values must be nonblank.")]
        [string[]]$RemoveReviewers,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty @('PolicyId', 'PolicyGuid') -PreferAssignedGuid -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterMap @{ Name = 'Identity' }
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview supervisory review policy')) {
                $change = @{
                    CmdletName             = 'Set-SupervisoryReviewPolicyV2'
                    Parameters             = $parameters
                    RefererPath            = '/settings/application-settings/cc'
                    ClientPage             = 'settings_appview@scc-runtime'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = 'Get-PurviewSupervisoryReviewPolicy'
                    VerifyReadbackName     = $true
                    RequireCanonicalName   = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName      = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $target.Name }
                    AllowReadbackById      = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackIdentity       = $targetIdentity
                    ResourceIdProperty     = @('PolicyId', 'PolicyGuid')
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
