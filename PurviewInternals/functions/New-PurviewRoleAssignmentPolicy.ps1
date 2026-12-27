function New-PurviewRoleAssignmentPolicy {
    <#
    .SYNOPSIS
    Creates a Exchange role assignment policy.

    .DESCRIPTION
    Runs New-RoleAssignmentPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RoleAssignmentPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewRoleAssignmentPolicy -Name 'Self-service mail' -Roles 'MyBaseOptions' -WhatIf

    Previews creation of the role assignment policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Description,

        [string[]]$Roles,

        [bool]$IsDefault,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank role assignment policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'Guid', 'Id', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'ExcludeServiceTypeHeader'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Exchange role assignment policy')) {
            $change = @{
                CmdletName                     = 'New-RoleAssignmentPolicy'
                Parameters                     = $parameters
                RefererPath                    = '/permissions'
                ClientPage                     = 'Permissions'
                UseExchangeAdmin               = $true
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewRoleAssignmentPolicy'
                ReadbackIdentity               = $Name
                RequireCanonicalName           = $true
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
