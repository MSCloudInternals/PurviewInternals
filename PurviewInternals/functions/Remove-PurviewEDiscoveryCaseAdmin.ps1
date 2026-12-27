function Remove-PurviewEDiscoveryCaseAdmin {
    <#
    .SYNOPSIS
    Remove Purview eDiscovery case administrator.

    .PARAMETER User
    Supply an identifier or a complete record from Get-PurviewEDiscoveryCaseAdmin.

    .PARAMETER AdditionalParameters
    Extra command parameters. Use the typed parameters for exposed fields.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Remove-PurviewEDiscoveryCaseAdmin -User 'reviewer@example.com' -WhatIf

    Previews removing one case administrator.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('InputObject')]
        [ValidateNotNullOrEmpty()]
        [object]$User,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$Raw
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $changes = Get-PurviewAdminResourceChange -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ConnectionGuard $connectionGuard
        foreach ($change in $changes) {
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Remove Purview eDiscovery case administrator')) {
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
