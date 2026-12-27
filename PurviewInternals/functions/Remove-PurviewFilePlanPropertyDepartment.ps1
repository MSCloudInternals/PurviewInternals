function Remove-PurviewFilePlanPropertyDepartment {
    <#
    .SYNOPSIS
    Removes a Purview file plan department.

    .DESCRIPTION
    Runs Remove-FilePlanPropertyDepartment through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the file plan department.

    .PARAMETER InputObject
    A single file plan record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.

    .EXAMPLE
    Remove-PurviewFilePlanPropertyDepartment -Identity 'Finance' -WhatIf

    Previews removal of the file plan property department without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'ByIdentity')]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'ByInputObject', ValueFromPipeline)]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview file plan department')) {
                $change = @{
                    CmdletName      = 'Remove-FilePlanPropertyDepartment'
                    Parameters      = @{ Identity = $targetIdentity; Confirm = $false }
                    RefererPath     = '/datalifecyclemanagement/microsoft365/labels'
                    ClientPage      = 'datalifecyclemanagementlabels@mip'
                    TenantId        = $TenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
