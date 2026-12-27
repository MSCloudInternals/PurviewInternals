function Set-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Updates a Purview compliance search.

    .DESCRIPTION
    Runs Set-ComplianceSearch through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER Identity
    The name or identifier of the compliance search.

    .PARAMETER InputObject
    A record or an unambiguous response envelope. Pipe individual records to process a collection.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-ComplianceSearch. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    Set-PurviewComplianceSearch -Identity 'Invoice review' -Description 'Reviewed by Finance' -WhatIf

    Previews the change to the Compliance search without writing changes.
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

        [string[]]$ExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$PublicFolderLocation,

        [string]$ContentMatchQuery,

        [string]$Description,

        [hashtable]$AdditionalParameters,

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

        $updates = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $updates.Remove('Identity')
        if ($updates.psbase.Count -eq 0) {
            throw 'Specify at least one update parameter.'
        }

        foreach ($target in $identities) {
            $targetIdentity = $target.Identity
            $parameters = $updates.Clone()
            $parameters.Identity = $targetIdentity
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview compliance search')) {
                $change = @{
                    CmdletName             = 'Set-ComplianceSearch'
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
