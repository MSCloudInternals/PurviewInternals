function Set-PurviewAcceptedDomain {
    <#
    .SYNOPSIS
    Updates an Exchange accepted domain.

    .DESCRIPTION
    Runs Set-AcceptedDomain through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name, assigned identifier, or complete record from the getter.

    .PARAMETER Name
    The new name to assign to the selected record.

    .PARAMETER MakeDefault
    Makes the selected domain the default accepted domain.

    .PARAMETER MatchSubDomains
    Whether the domain also matches its subdomains.

    .PARAMETER OutboundOnly
    Whether the domain is for outbound mail only.

    .PARAMETER DomainType
    The Exchange domain type (Authoritative, InternalRelay, or ExternalRelay).

    .PARAMETER AdditionalParameters
    Extra parameters for Set-AcceptedDomain. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Set-PurviewAcceptedDomain -Identity 'finance.example.com' -DomainType InternalRelay -WhatIf

    Previews the change to the accepted domain without writing changes.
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

        [ValidateSet('Authoritative', 'InternalRelay', 'ExternalRelay')]
        [string]$DomainType,

        [switch]$MakeDefault,

        [bool]$MatchSubDomains,

        [bool]$OutboundOnly,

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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Update Exchange accepted domain')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
