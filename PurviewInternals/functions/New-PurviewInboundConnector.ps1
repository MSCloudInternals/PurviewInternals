function New-PurviewInboundConnector {
    <#
    .SYNOPSIS
    Creates an Exchange inbound connector.

    .DESCRIPTION
    Runs New-InboundConnector through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-InboundConnector. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    New-PurviewInboundConnector -Name 'Partner inbound' -ConnectorType Partner -SenderDomains 'partner.example.com' -RequireTls $true -WhatIf

    Previews creation of the inbound connector without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [ValidateSet('OnPremises', 'Partner')]
        [string]$ConnectorType,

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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Create Exchange inbound connector')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
