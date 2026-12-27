function New-PurviewRemoteDomain {
    <#
    .SYNOPSIS
    Creates an Exchange remote domain.

    .DESCRIPTION
    Runs New-RemoteDomain through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RemoteDomain. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after up to three reads.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    New-PurviewRemoteDomain -Name 'Finance domain' -DomainName 'finance.example.com' -WhatIf

    Previews creation of the remote domain without writing changes.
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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Create Exchange remote domain')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
