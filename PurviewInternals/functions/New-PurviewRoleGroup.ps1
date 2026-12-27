function New-PurviewRoleGroup {
    <#
    .SYNOPSIS
    Creates a Purview role group.

    .PARAMETER Roles
    Management roles to assign to the new role group.

    .PARAMETER Members
    Initial members of the role group.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RoleGroup. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified role group after up to three readback attempts.

    .EXAMPLE
    New-PurviewRoleGroup -Name 'Finance reviewers' -Roles 'View-Only Recipients' -WhatIf

    Previews creation of the role group without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string[]]$Roles,

        [string[]]$Members,

        [string]$Description,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'Specify a nonblank role group name.'
    }

    foreach ($field in 'Roles', 'Members') {
        if ($PSBoundParameters.ContainsKey($field)) {
            foreach ($value in @($PSBoundParameters[$field])) {
                if ([string]::IsNullOrWhiteSpace($value)) {
                    throw "Specify nonblank values for -$field."
                }
            }
        }
    }

    $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
    $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview role group')) {
        $change = @{
            CmdletName           = 'New-RoleGroup'
            Parameters           = $parameters
            RefererPath          = '/settings/purviewpermissions'
            ClientPage           = 'purviewpermissions@permission'
            TenantId             = $TenantId
            ConnectionGuard      = $connectionGuard
            PassThru             = $PassThru
            ReadbackCmdlet       = 'Get-RoleGroup'
            VerifyReadbackName   = $true
            ReadbackIdentity     = $Name
            ResourceIdProperty   = 'RoleGroupId', 'RoleId'
            RequireCanonicalName = $true
        }
        Invoke-PurviewComplianceAdminChange @change
    }
}
