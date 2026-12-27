function Close-PurviewComplianceCase {
    <#
    .SYNOPSIS
    Closes a Purview compliance case.

    .DESCRIPTION
    Runs Close-ComplianceCase through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the compliance case.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Close-PurviewComplianceCase -Identity 'Invoice dispute' -WhatIf

    Previews closing the Compliance case without writing changes.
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

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject -ResourceIdProperty 'CaseId' -PreferAssignedGuid -IncludeSourceField
        }
        else {
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity -IncludeSourceField
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity; Confirm = $false }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Close Purview compliance case')) {
                $change = @{
                    CmdletName             = 'Close-ComplianceCase'
                    Parameters             = $parameters
                    RefererPath            = '/ediscovery'
                    ClientPage             = 'ediscovery@scc'
                    TenantId               = $TenantId
                    ConnectionGuard        = $connectionGuard
                    PassThru               = $PassThru
                    ReadbackGetter         = 'Get-PurviewComplianceCase'
                    VerifyReadbackName     = $true
                    ReadbackInputName      = $target.Name
                    ReadbackIdentity       = $targetIdentity
                    ResourceIdProperty     = 'CaseId'
                    ReadbackIdentitySource = $target.SourceField
                    ReadbackAssignedGuids  = $target.AssignedGuids
                }
                Invoke-PurviewComplianceAdminChange @change
            }
        }
    }
}
