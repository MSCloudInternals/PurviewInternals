function Remove-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Removes a Purview compliance search.

    .DESCRIPTION
    Runs Remove-ComplianceSearch through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the compliance search.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewComplianceSearch -Identity 'Invoice review' -WhatIf

    Previews removal of the Compliance search without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'SearchId'
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview compliance search')) {
                $change = @{
                    CmdletName      = 'Remove-ComplianceSearch'
                    Parameters      = $parameters
                    RefererPath     = '/ediscovery'
                    ClientPage      = 'ediscovery@scc'
                    TenantId        = $TenantId
                    ConnectionGuard = $connectionGuard
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
