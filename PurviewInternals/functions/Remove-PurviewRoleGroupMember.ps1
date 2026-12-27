function Remove-PurviewRoleGroupMember {
    <#
    .SYNOPSIS
    Remove a member from a Purview role group.

    .PARAMETER Identity
    The name or identifier of the role group.

    .PARAMETER InputObject
    A role group record or an unambiguous response envelope.

    .PARAMETER Member
    The name or identifier of the member.

    .PARAMETER AdditionalParameters
    Extra parameters for Remove-RoleGroupMember. Use the typed parameters for exposed fields.

    .EXAMPLE
    Remove-PurviewRoleGroupMember -Identity 'Finance reviewers' -Member 'reviewer@example.com' -WhatIf

    Previews removing one reviewer from the group.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Member,

        [hashtable]$AdditionalParameters,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        if ([string]::IsNullOrWhiteSpace($Member)) {
            throw 'Specify a nonblank member identity.'
        }

        $identities = @(if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RoleGroupId', 'RoleId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        })

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $parameters.Member = $Member.Trim()
        $parameters.Confirm = $false
        foreach ($target in $identities) {
            $parameters.Identity = $target
            if ($PSCmdlet.ShouldProcess($target, 'Remove a member from Purview role group')) {
                $change = @{
                    CmdletName      = 'Remove-RoleGroupMember'
                    Parameters      = $parameters
                    RefererPath     = '/settings/purviewpermissions'
                    ClientPage      = 'purviewpermissions@permission'
                    TenantId        = $TenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
