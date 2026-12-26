function Set-PurviewManagementRoleAssignment {
    <#
    .SYNOPSIS
    Update Exchange management role assignment.

    .PARAMETER Identity
    Supply an identifier or a complete record from Get-PurviewManagementRoleAssignment.

    .PARAMETER PassThru
    Returns the verified record after up to three reads through Get-PurviewManagementRoleAssignment.

    .PARAMETER AdditionalParameters
    Extra command parameters. Use the typed parameters for exposed fields.

    .PARAMETER Raw
    Returns the validated write response in its original shape.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('InputObject')]
        [ValidateNotNullOrEmpty()]
        [object]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [bool]$Enabled,

        [ValidateNotNullOrEmpty()]
        [string]$CustomRecipientWriteScope,

        [ValidateNotNullOrEmpty()]
        [string]$CustomConfigWriteScope,

        [ValidateNotNullOrEmpty()]
        [string]$RecipientRelativeWriteScope,

        [ValidateNotNullOrEmpty()]
        [string]$ExclusiveRecipientWriteScope,

        [ValidateNotNullOrEmpty()]
        [string]$ExclusiveConfigWriteScope,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru,

        [switch]$Raw
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $changes = Get-PurviewAdminResourceChange -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ConnectionGuard $connectionGuard
        foreach ($change in $changes) {
            if ($PSCmdlet.ShouldProcess($change.ReadbackIdentity, 'Update Exchange management role assignment')) {
                Invoke-PurviewComplianceAdminChange @change -ExcludeServiceTypeHeader
            }
        }
    }
}
