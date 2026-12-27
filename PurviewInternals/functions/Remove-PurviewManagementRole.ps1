function Remove-PurviewManagementRole {
    <#
    .SYNOPSIS
    Remove Exchange management role.

    .PARAMETER Identity
    Supply an identifier or a complete record from Get-PurviewManagementRole.

    .PARAMETER AdditionalParameters
    Extra command parameters. Use the typed parameters for exposed fields.

    .PARAMETER Raw
    Returns the validated write response in its original shape.

    .EXAMPLE
    Remove-PurviewManagementRole -Identity 'Recipient reviewers' -WhatIf

    Previews removal of the management role without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('InputObject')]
        [ValidateNotNullOrEmpty()]
        [object]$Identity,

        [switch]$Recurse,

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
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Remove Exchange management role')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
