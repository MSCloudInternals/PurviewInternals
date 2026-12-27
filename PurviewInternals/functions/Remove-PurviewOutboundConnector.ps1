function Remove-PurviewOutboundConnector {
    <#
    .SYNOPSIS
    Removes an Exchange outbound connector.

    .DESCRIPTION
    Runs Remove-OutboundConnector through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name, assigned identifier, or complete record from the getter.

    .PARAMETER AdditionalParameters
    Extra parameters for Remove-OutboundConnector. Use the typed parameters for exposed fields.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Remove-PurviewOutboundConnector -Identity 'Partner outbound' -WhatIf

    Previews removal of the outbound connector without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('InputObject', 'ExchangeObjectId', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [object]$Identity,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$Raw
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $changes = Get-PurviewMailFlowChange -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ConnectionGuard $connectionGuard
        foreach ($change in $changes) {
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Remove Exchange outbound connector')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
