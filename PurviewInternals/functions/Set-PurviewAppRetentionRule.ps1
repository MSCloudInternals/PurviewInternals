function Set-PurviewAppRetentionRule {
    <#
    .SYNOPSIS
    Updates a Purview app retention rule.

    .DESCRIPTION
    Runs Set-AppRetentionComplianceRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the app retention rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AppRetentionComplianceRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$Comment,

        [Nullable[int]]$RetentionDuration,

        [string]$RetentionComplianceAction,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PolicyOwnedRule -PreferAssignedGuid -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'Policy'
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview app retention rule')) {
                $change = @{
                    CmdletName                = 'Set-AppRetentionComplianceRule'
                    Parameters                = $parameters
                    RefererPath               = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                    ClientPage                = 'datalifecyclemanagementretentionpolicies@mip'
                    TenantId                  = $TenantId
                    ConnectionGuard           = $connectionGuard
                    PassThru                  = $PassThru
                    ReadbackGetter            = 'Get-PurviewAppRetentionRule'
                    VerifyReadbackName        = $true
                    ReadbackInputName         = $target.Name
                    ReadbackIdentity          = $targetIdentity
                    ResourceIdProperty        = 'RuleId'
                    ReadbackIdentitySource    = $target.SourceField
                    ReadbackAssignedGuids     = $target.AssignedGuids
                    ReadbackPolicyIdentifiers = $target.PolicyIdentifiers
                    PolicyOwnedRule           = $true
                    RequirePolicyMatch        = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
