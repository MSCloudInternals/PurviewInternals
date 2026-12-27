function Add-PurviewRoleGroupMember {
    <#
    .SYNOPSIS
    Add a member to a Purview role group.

    .PARAMETER Identity
    The name or identifier of the role group.

    .PARAMETER InputObject
    A role group record or an unambiguous response envelope.

    .PARAMETER Member
    The name or identifier of the member.

    .PARAMETER AdditionalParameters
    Extra parameters for Add-RoleGroupMember. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the member records from one read of the role group after the write.

    .EXAMPLE
    Add-PurviewRoleGroupMember -Identity 'Finance reviewers' -Member 'reviewer@example.com' -WhatIf

    Previews adding one reviewer to the group.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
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

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        $requestTenantId = $TenantId
        if ([string]::IsNullOrWhiteSpace($requestTenantId)) {
            $requestTenantId = $connectionGuard.ConnectionTenantId
        }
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
        foreach ($target in $identities) {
            $parameters.Identity = $target
            if ($PSCmdlet.ShouldProcess($target, 'Add a member to Purview role group')) {
                $change = @{
                    CmdletName      = 'Add-RoleGroupMember'
                    Parameters      = $parameters
                    RefererPath     = '/settings/purviewpermissions'
                    ClientPage      = 'purviewpermissions@permission'
                    TenantId        = $requestTenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change

                if ($PassThru) {
                    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
                    try {
                        $membersAfterChange = @(Get-PurviewRoleGroupMember -Identity $target -TenantId $requestTenantId -ErrorAction Stop)
                    }
                    finally {
                        Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
                    }
                    $membersAfterChange
                }
            }
        }
    }
}
