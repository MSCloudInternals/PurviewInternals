function New-PurviewFilePlanPropertyReferenceId {
    <#
    .SYNOPSIS
    Creates a Purview file plan reference ID.

    .DESCRIPTION
    Runs New-FilePlanPropertyReferenceId through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Name
    Name of the file plan reference ID.

    .PARAMETER Comment
    Comment associated with the file plan reference ID.

    .PARAMETER AdditionalParameters
    Extra parameters for New-FilePlanPropertyReferenceId. Use the typed parameters for exposed fields.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.

    .PARAMETER PassThru
    Returns the uniquely verified record after creation.

    .EXAMPLE
    New-PurviewFilePlanPropertyReferenceId -Name 'FIN-2026' -WhatIf

    Previews creation of the file plan reference ID without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank file plan reference ID name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'CitationJurisdiction', 'ParentCategory'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview file plan reference ID')) {
            $change = @{
                CmdletName           = 'New-FilePlanPropertyReferenceId'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/microsoft365/labels'
                ClientPage           = 'datalifecyclemanagementlabels@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
                ReadbackGetter       = 'Get-PurviewFilePlanPropertyReferenceId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
