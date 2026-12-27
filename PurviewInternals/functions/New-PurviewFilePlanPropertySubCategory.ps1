function New-PurviewFilePlanPropertySubCategory {
    <#
    .SYNOPSIS
    Creates a Purview file plan subcategory.

    .DESCRIPTION
    Runs New-FilePlanPropertySubCategory through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Name
    Name of the file plan subcategory.

    .PARAMETER Comment
    Comment associated with the file plan subcategory.

    .PARAMETER ParentCategory
    Name or identifier of the parent file plan category.

    .PARAMETER AdditionalParameters
    Extra parameters for New-FilePlanPropertySubCategory. Use the typed parameters for exposed fields.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.

    .PARAMETER PassThru
    Returns the uniquely verified record after creation.

    .EXAMPLE
    New-PurviewFilePlanPropertySubCategory -Name 'Invoices' -ParentCategory 'Financial records' -WhatIf

    Previews creation of the file plan subcategory without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ParentCategory,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank file plan subcategory name.'
        }

        if ([string]::IsNullOrWhiteSpace($ParentCategory)) {
            throw 'Specify a nonblank parent file plan category.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'CitationJurisdiction', 'ParentCategory'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview file plan subcategory')) {
            $change = @{
                CmdletName             = 'New-FilePlanPropertySubCategory'
                Parameters             = $parameters
                RefererPath            = '/datalifecyclemanagement/microsoft365/labels'
                ClientPage             = 'datalifecyclemanagementlabels@mip'
                TenantId               = $TenantId
                ConnectionGuard        = $connectionGuard
                PassThru               = $PassThru
                ReadbackIdentity       = $Name
                RequireCanonicalName   = $true
                ExpectedFilePlanParent = $ParentCategory
                ReadbackGetter         = 'Get-PurviewFilePlanPropertySubCategory'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
