function New-PurviewManagementRoleAssignment {
    <#
    .SYNOPSIS
    Creates a Purview management role assignment.

    .DESCRIPTION
    Runs New-ManagementRoleAssignment through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ManagementRoleAssignment. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewManagementRoleAssignment -Role 'View-Only Recipients' -User 'reviewer@example.com' -WhatIf

    Previews assignment of the role to one user.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Role,

        [string]$Name,

        [string]$User,

        [string]$SecurityGroup,

        [string]$Policy,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if (-not (Get-PurviewComplianceIdentifier -Value $Role)) {
            throw 'Specify a valid management role name or assigned identity.'
        }
        if ($PSBoundParameters.ContainsKey('Name') -and [string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank management role assignment name.'
        }

        $assigneeFields = @('User', 'SecurityGroup', 'Policy', 'App', 'RoleAssignee')
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'RoleAssigneeName' -AllowAdditionalParameter @('User', 'SecurityGroup', 'Policy')
        $assignees = @($assigneeFields.Where({ $parameters.ContainsKey($_) }))
        if ($assignees.Count -ne 1 -or -not (Get-PurviewComplianceIdentifier -Value $parameters[$assignees[0]])) {
            throw 'Specify exactly one valid assignee using User, SecurityGroup, Policy, or an assignee key in AdditionalParameters.'
        }

        $assigneeParameter = $assignees[0]
        $expectedAssignment = @{
            Role                      = $Role
            RoleAssignee              = $parameters[$assigneeParameter]
            RoleAssigneeName          = $parameters[$assigneeParameter]
            User                      = $null
            SecurityGroup             = $null
            Policy                    = $null
            App                       = $null
            Computer                  = $null
            CustomRecipientWriteScope = $parameters['CustomRecipientWriteScope']
            RoleAssigneeType          = switch ($assigneeParameter) {
                'User' { 'User' }
                'SecurityGroup' { 'SecurityGroup', 'RoleGroup', 'UniversalSecurityGroup' }
                'Policy' { 'RoleAssignmentPolicy', 'Policy' }
            }
        }
        $expectedAssignment[$assigneeParameter] = $parameters[$assigneeParameter]
        $targetName = if ($Name) { $Name } else { $Role }

        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($targetName, 'Create Purview management role assignment')) {
            $change = @{
                CmdletName                     = 'New-ManagementRoleAssignment'
                Parameters                     = $parameters
                RefererPath                    = '/permissions'
                ClientPage                     = 'Permissions'
                UseExchangeAdmin               = $true
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewManagementRoleAssignment'
                ReadbackIdentity               = $Name
                ExpectedAssignmentProperties   = $expectedAssignment
                RequireCanonicalName           = [bool]$Name
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
