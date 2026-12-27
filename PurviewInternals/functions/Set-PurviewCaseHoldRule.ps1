function Set-PurviewCaseHoldRule {
    <#
    .SYNOPSIS
    Updates a Purview case hold rule.

    .DESCRIPTION
    Runs Set-CaseHoldRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the case hold rule.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-CaseHoldRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewCaseHoldRule -Identity 'Invoice hold' -ContentMatchQuery 'subject:invoice' -WhatIf

    Previews the change to the case hold rule without writing changes.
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

        [string]$ContentMatchQuery,

        [bool]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PolicyOwnedRule -ValidatePolicyOwnership -PreferAssignedGuid -ValidateRuleIdentity -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ParameterMap @{ Name = 'Identity' } -ReservedParameter @('Policy', 'PolicyId', 'PolicyGuid', 'PolicyName', 'RuleId')
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview case hold rule')) {
                $change = @{
                    CmdletName                    = 'Set-CaseHoldRule'
                    Parameters                    = $parameters
                    RefererPath                   = '/ediscovery'
                    ClientPage                    = 'eDiscovery'
                    TenantId                      = $TenantId
                    ConnectionGuard               = $connectionGuard
                    PassThru                      = $PassThru
                    ReadbackGetter                = 'Get-PurviewCaseHoldRule'
                    VerifyReadbackName            = $true
                    RequireCanonicalName          = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName             = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $target.Name }
                    AllowReadbackById             = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackIdentity              = $targetIdentity
                    ResourceIdProperty            = 'RuleId'
                    ReadbackIdentitySource        = $target.SourceField
                    ReadbackAssignedGuids         = $target.AssignedGuids
                    ReadbackPolicyIdentifiers     = $target.PolicyIdentifiers
                    PolicyOwnedRule               = $true
                    RequirePolicyMatch            = $true
                    ValidateWriteAcknowledgement  = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
