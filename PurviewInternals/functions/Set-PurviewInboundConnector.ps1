function Set-PurviewInboundConnector {
    <#
    .SYNOPSIS
    Updates an Exchange inbound connector.

    .DESCRIPTION
    Runs Set-InboundConnector through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name, assigned identifier, or complete record from the getter.

    .PARAMETER Name
    The new name to assign to the selected record.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-InboundConnector. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Set-PurviewInboundConnector -Identity 'Partner inbound' -RequireTls $true -WhatIf

    Previews the change to the inbound connector without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('InputObject', 'ExchangeObjectId', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [object]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [bool]$Enabled,

        [string[]]$SenderDomains,

        [string[]]$SenderIPAddresses,

        [string]$TlsSenderCertificateName,

        [bool]$RequireTls,

        [bool]$RestrictDomainsToIPAddresses,

        [bool]$RestrictDomainsToCertificate,

        [string]$Comment,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru,

        [switch]$Raw
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $changes = Get-PurviewMailFlowChange -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ConnectionGuard $connectionGuard
        foreach ($change in $changes) {
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Update Exchange inbound connector')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
