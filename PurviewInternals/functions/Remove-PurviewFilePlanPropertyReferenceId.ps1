function Remove-PurviewFilePlanPropertyReferenceId {
    <#
    .SYNOPSIS
    Removes a Purview file plan reference ID.

    .DESCRIPTION
    Runs Remove-FilePlanPropertyReferenceId through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Identity
    Name or ID of the file plan reference ID.

    .PARAMETER InputObject
    A single file plan record or a response envelope containing records.
    Pipe multiple records as separate pipeline items.

    .PARAMETER ByInputObject
    Binds each pipeline item as a whole record or envelope.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.
    #>
    [CmdletBinding(DefaultParameterSetName = 'ByIdentity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'ByIdentity', ValueFromPipelineByPropertyName)]
        [Alias('Name', 'Guid', 'ImmutableId', 'Id')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [Parameter(Mandatory, ParameterSetName = 'ByInputObject', ValueFromPipeline)]
        [object]$InputObject,

        [Parameter(ParameterSetName = 'ByInputObject')]
        [switch]$ByInputObject,

        [string]$TenantId
    )

    begin {
        $connectionGuard = Get-PurviewComplianceConnectionGuard
        $identityWasSpecified = $PSBoundParameters.ContainsKey('Identity')
    }

    process {
        $identities = if ($PSCmdlet.ParameterSetName -eq 'ByInputObject') {
            Resolve-PurviewCompliancePipelineIdentity -InputObject $InputObject
        }
        else {
            if (-not $identityWasSpecified -and $MyInvocation.ExpectingInput) {
                # Property binding can hide an ambiguous envelope behind its Identity or Name.
                $null = Resolve-PurviewCompliancePipelineIdentity -InputObject $_
            }
            Resolve-PurviewCompliancePipelineIdentity -Identity $Identity
        }

        foreach ($targetIdentity in $identities) {
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview file plan reference ID')) {
                $change = @{
                    CmdletName      = 'Remove-FilePlanPropertyReferenceId'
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
