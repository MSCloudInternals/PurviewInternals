function New-PurviewAcceptedDomain {
    <#
    .SYNOPSIS
    Creates an Exchange accepted domain.

    .DESCRIPTION
    Runs New-AcceptedDomain through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Name
    The display name for the accepted domain.

    .PARAMETER DomainName
    The SMTP domain to accept, such as example.org.

    .PARAMETER DomainType
    The Exchange domain type (Authoritative, InternalRelay, or ExternalRelay).

    .PARAMETER AdditionalParameters
    Extra parameters for New-AcceptedDomain. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    New-PurviewAcceptedDomain -Name 'Finance domain' -DomainName 'finance.example.com' -WhatIf

    Previews creation of the accepted domain without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DomainName,

        [ValidateSet('Authoritative', 'InternalRelay', 'ExternalRelay')]
        [string]$DomainType,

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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Create Exchange accepted domain')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
