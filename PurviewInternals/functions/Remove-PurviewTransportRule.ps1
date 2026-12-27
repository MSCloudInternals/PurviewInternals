function Remove-PurviewTransportRule {
    <#
    .SYNOPSIS
    Removes a Purview Exchange transport rule.

    .DESCRIPTION
    Runs Remove-TransportRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange transport rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewTransportRule -Identity 'Invoice review' -WhatIf

    Previews removal of the transport rule without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PreferAssignedGuid -ValidateRecordIdentity -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview Exchange transport rule')) {
                $change = @{
                    CmdletName                   = 'Remove-TransportRule'
                    ValidateWriteAcknowledgement = $true
                    Parameters                   = $parameters
                    RefererPath                  = '/mailflow/rules'
                    ClientPage                   = 'MailFlowRules'
                    UseExchangeAdmin             = $true
                    ResourceIdProperty           = @('RuleId')
                    TenantId                     = $TenantId
                    ConnectionGuard              = $connectionGuard
                    VerifyReadbackName           = $true
                    AllowReadbackById            = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    ReadbackIdentity             = $target.Identity
                    ReadbackInputName            = $target.Name
                    ReadbackIdentitySource       = $target.SourceField
                    ReadbackAssignedGuids        = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
