function Update-PurviewRoleGroupMember {
    <#
    .SYNOPSIS
    Replace the membership of a Purview role group.

    .PARAMETER Identity
    The name or identifier of the role group.

    .PARAMETER InputObject
    A role group record or an unambiguous response envelope.

    .PARAMETER Members
    The complete replacement membership. Supply an empty array to clear the group.

    .PARAMETER AdditionalParameters
    Extra parameters for Update-RoleGroupMember. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the member records from one read of the role group after the write.

    .EXAMPLE
    Update-PurviewRoleGroupMember -Identity 'Finance reviewers' -Members 'reviewer@example.com', 'auditor@example.com' -WhatIf

    Previews replacement of the entire membership list. Include every member you want to keep.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$Members,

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
        foreach ($memberIdentity in $Members) {
            if ([string]::IsNullOrWhiteSpace($memberIdentity)) {
                throw 'Specify nonblank values for -Members.'
            }
        }

        $identities = @(if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RoleGroupId', 'RoleId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        })

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $parameters.Confirm = $false
        foreach ($target in $identities) {
            $parameters.Identity = $target
            if ($PSCmdlet.ShouldProcess($target, 'Replace the membership of Purview role group')) {
                $change = @{
                    CmdletName      = 'Update-RoleGroupMember'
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
