function Disable-PurviewTransportRule {
    <#
    .SYNOPSIS
    Disables a Purview Exchange transport rule.

    .DESCRIPTION
    Runs Disable-TransportRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the Exchange transport rule.

    .PARAMETER Name
    The canonical name of the Exchange transport rule.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Disable-PurviewTransportRule -Identity 'Invoice review' -WhatIf

    Previews disabling the transport rule without writing changes.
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

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RuleId' -PreferAssignedGuid -ValidateRecordIdentity -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Disable Purview Exchange transport rule')) {
                $change = @{
                    CmdletName                   = 'Disable-TransportRule'
                    ValidateWriteAcknowledgement = $true
                    Parameters                   = $parameters
                    RefererPath                  = '/mailflow/rules'
                    ClientPage                   = 'MailFlowRules'
                    UseExchangeAdmin             = $true
                    ResourceIdProperty           = @('RuleId')
                    TenantId                     = $TenantId
                    ConnectionGuard              = $connectionGuard
                    PassThru                     = $PassThru
                    ReadbackGetter               = 'Get-PurviewTransportRule'
                    ExpectedReadbackState        = 'Disabled'
                    VerifyReadbackName           = $true
                    AllowReadbackById            = $PSCmdlet.ParameterSetName -eq 'ByIdentity'
                    RequireCanonicalName         = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackInputName            = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $target.Name }
                    ReadbackIdentity             = $targetIdentity
                    ReadbackIdentitySource       = $target.SourceField
                    ReadbackAssignedGuids        = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
