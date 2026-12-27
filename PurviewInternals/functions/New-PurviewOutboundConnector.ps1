function New-PurviewOutboundConnector {
    <#
    .SYNOPSIS
    Creates an Exchange outbound connector.

    .DESCRIPTION
    Runs New-OutboundConnector through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-OutboundConnector. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    New-PurviewOutboundConnector -Name 'Partner outbound' -ConnectorType Partner -RecipientDomains 'partner.example.com' -UseMXRecord $true -WhatIf

    Previews creation of the outbound connector without writing changes.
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

        [string[]]$RecipientDomains,

        [string[]]$SmartHosts,

        [bool]$UseMXRecord,

        [ValidateSet('DomainValidation', 'CertificateValidation', 'EncryptionOnly')]
        [string]$TlsSettings,

        [string]$TlsDomain,

        [bool]$IsTransportRuleScoped,

        [bool]$RouteAllMessagesViaOnPremises,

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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Create Exchange outbound connector')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
