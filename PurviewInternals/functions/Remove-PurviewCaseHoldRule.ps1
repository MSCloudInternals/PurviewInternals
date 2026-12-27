function Remove-PurviewCaseHoldRule {
    <#
    .SYNOPSIS
    Removes a Purview case hold rule.

    .DESCRIPTION
    Runs Remove-CaseHoldRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the case hold rule.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .EXAMPLE
    Remove-PurviewCaseHoldRule -Identity 'Invoice hold' -WhatIf

    Previews removal of the case hold rule without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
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

        [string]$TenantId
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

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview case hold rule')) {
                $change = @{
                    CmdletName                    = 'Remove-CaseHoldRule'
                    Parameters                    = $parameters
                    RefererPath                   = '/ediscovery'
                    ClientPage                    = 'eDiscovery'
                    TenantId                      = $TenantId
                    ConnectionGuard               = $connectionGuard
                    ResourceIdProperty            = 'RuleId'
                    PolicyOwnedRule               = $true
                    VerifyReadbackName            = $true
                    RequireCanonicalName          = $PSCmdlet.ParameterSetName -eq 'ByName'
                    AllowReadbackById             = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackIdentity              = $target.Identity
                    ReadbackInputName             = $target.Name
                    ReadbackIdentitySource        = $target.SourceField
                    ReadbackAssignedGuids         = $target.AssignedGuids
                    ReadbackPolicyIdentifiers     = $target.PolicyIdentifiers
                    ValidateWriteAcknowledgement  = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
