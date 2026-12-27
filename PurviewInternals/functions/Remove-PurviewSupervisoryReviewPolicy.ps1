function Remove-PurviewSupervisoryReviewPolicy {
    <#
    .SYNOPSIS
    Removes a Purview supervisory review policy.

    .DESCRIPTION
    Runs Remove-SupervisoryReviewPolicyV2 through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the supervisory review policy.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .EXAMPLE
    Remove-PurviewSupervisoryReviewPolicy -Identity 'Trade review' -WhatIf

    Previews removal of the supervisory review policy without writing changes.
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
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty @('PolicyId', 'PolicyGuid') -PreferAssignedGuid
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($target in $identities) {
            $parameters = @{ Identity = $target; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($target, 'Remove Purview supervisory review policy')) {
                $change = @{
                    CmdletName         = 'Remove-SupervisoryReviewPolicyV2'
                    Parameters         = $parameters
                    RefererPath        = '/settings/application-settings/cc'
                    ClientPage         = 'settings_appview@scc-runtime'
                    TenantId           = $TenantId
                    ConnectionGuard    = $connectionGuard
                    ResourceIdProperty = @('PolicyId', 'PolicyGuid')
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
