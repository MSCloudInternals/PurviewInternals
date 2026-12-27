function Remove-PurviewRoleGroup {
    <#
    .SYNOPSIS
    Removes a Purview role group.

    .DESCRIPTION
    Runs Remove-RoleGroup through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the role group.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewRoleGroup -Identity 'Finance reviewers' -WhatIf

    Previews removal of the role group without writing changes.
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

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = @(if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'RoleGroupId', 'RoleId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        })

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview role group')) {
                $change = @{
                    CmdletName      = 'Remove-RoleGroup'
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
