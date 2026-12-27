function Start-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Starts a Purview compliance search.

    .DESCRIPTION
    Runs Start-ComplianceSearch through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the compliance search.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Start-PurviewComplianceSearch -Identity 'Invoice review' -WhatIf

    Previews starting the Compliance search without writing changes.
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

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'SearchId' -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Start Purview compliance search')) {
                $change = @{
                    CmdletName             = 'Start-ComplianceSearch'
                    Parameters             = $parameters
                    RefererPath            = '/ediscovery'
                    ClientPage             = 'ediscovery@scc'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = 'Get-PurviewComplianceSearch'
                    VerifyReadbackName     = $true
                    ReadbackInputName      = $target.Name
                    ReadbackIdentity       = $targetIdentity
                    ResourceIdProperty     = 'SearchId'
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
