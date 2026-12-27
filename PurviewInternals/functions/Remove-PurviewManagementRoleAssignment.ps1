function Remove-PurviewManagementRoleAssignment {
    <#
    .SYNOPSIS
    Removes a Purview management role assignment.

    .DESCRIPTION
    Runs Remove-ManagementRoleAssignment through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the management role assignment.

    .PARAMETER Name
    The canonical name of the resource.

    .PARAMETER InputObject
    A record, a native collection of records, or an unambiguous response envelope.
    You can also pipe individual records.

    .EXAMPLE
    Remove-PurviewManagementRoleAssignment -Identity 'Invoice reviewers' -WhatIf

    Previews removal of the management role assignment without writing changes.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ParameterSetName = 'ByIdentity')]
        [Alias('Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'ByName')]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'ByInputObject')]
        [object]$InputObject,

        [string]$TenantId
    )

    begin {
        # Validate every pipeline record before dispatching the first write.
        $pending = [System.Collections.Generic.List[object]]::new()
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -PreferAssignedGuid -ValidateRecordIdentity -ValidateAssignmentPrincipal -IncludeSourceField
        }
        else {
            $directIdentity = if ($PSCmdlet.ParameterSetName -eq 'ByName') { $Name } else { $Identity }
            Resolve-PurviewCompliancePipelineIdentity -Identity $directIdentity -IncludeSourceField
        }

        foreach ($target in $identities) { $pending.Add($target) }
    }

    end {
        foreach ($target in $pending) {
            $parameters = @{ Identity = $target.Identity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target.Identity, 'Remove Purview management role assignment')) {
                $change = @{
                    CmdletName                     = 'Remove-ManagementRoleAssignment'
                    Parameters                     = $parameters
                    RefererPath                    = '/permissions'
                    ClientPage                     = 'Permissions'
                    UseExchangeAdmin               = $true
                    TenantId                       = $TenantId
                    ConnectionGuard                = $connectionGuard
                    RequireCanonicalName           = $PSCmdlet.ParameterSetName -eq 'ByName'
                    ReadbackIdentity               = $target.Identity
                    ReadbackInputName              = if ($PSCmdlet.ParameterSetName -ne 'ByIdentity') { $target.Name }
                    ReadbackAssignedGuids          = $target.AssignedGuids
                    RequireVerifiedAcknowledgement = $true
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
