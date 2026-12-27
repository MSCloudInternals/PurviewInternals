function New-PurviewFilePlanPropertyCitation {
    <#
    .SYNOPSIS
    Creates a Purview file plan citation.

    .DESCRIPTION
    Runs New-FilePlanPropertyCitation through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Name
    Name of the file plan citation.

    .PARAMETER Comment
    Comment associated with the file plan citation.

    .PARAMETER CitationJurisdiction
    Jurisdiction associated with the citation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-FilePlanPropertyCitation. Use the typed parameters for exposed fields.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.

    .PARAMETER PassThru
    Returns the uniquely verified record after creation.

    .EXAMPLE
    New-PurviewFilePlanPropertyCitation -Name 'Records schedule section 4' -WhatIf

    Previews creation of the file plan property citation without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [string]$CitationJurisdiction,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank file plan citation name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'CitationJurisdiction', 'ParentCategory'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview file plan citation')) {
            $change = @{
                CmdletName           = 'New-FilePlanPropertyCitation'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/microsoft365/labels'
                ClientPage           = 'datalifecyclemanagementlabels@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
                ReadbackGetter       = 'Get-PurviewFilePlanPropertyCitation'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
