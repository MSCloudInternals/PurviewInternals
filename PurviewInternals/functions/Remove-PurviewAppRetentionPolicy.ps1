function Remove-PurviewAppRetentionPolicy {
    <#
    .SYNOPSIS
    Removes a Purview app retention policy.

    .DESCRIPTION
    Runs Remove-AppRetentionCompliancePolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the app retention policy.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewAppRetentionPolicy -Identity 'Planner records' -WhatIf

    Previews removal of the app retention policy without writing changes.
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
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'PolicyId' -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview app retention policy')) {
                $change = @{
                    CmdletName      = 'Remove-AppRetentionCompliancePolicy'
                    Parameters      = $parameters
                    RefererPath     = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                    ClientPage      = 'datalifecyclemanagementretentionpolicies@mip'
                    TenantId        = $TenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
