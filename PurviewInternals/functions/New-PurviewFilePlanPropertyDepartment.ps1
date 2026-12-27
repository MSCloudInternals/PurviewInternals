function New-PurviewFilePlanPropertyDepartment {
    <#
    .SYNOPSIS
    Creates a Purview file plan department.

    .DESCRIPTION
    Runs New-FilePlanPropertyDepartment through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER Name
    Name of the file plan department.

    .PARAMETER Comment
    Comment associated with the file plan department.

    .PARAMETER AdditionalParameters
    Extra parameters for New-FilePlanPropertyDepartment. Use the typed parameters for exposed fields.

    .PARAMETER TenantId
    Tenant to target. Defaults to the active Purview tenant.

    .PARAMETER PassThru
    Returns the uniquely verified record after creation.

    .EXAMPLE
    New-PurviewFilePlanPropertyDepartment -Name 'Finance' -WhatIf

    Previews creation of the file plan property department without writing changes.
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
            throw 'Specify a nonblank file plan department name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'CitationJurisdiction', 'ParentCategory'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview file plan department')) {
            $change = @{
                CmdletName           = 'New-FilePlanPropertyDepartment'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/microsoft365/labels'
                ClientPage           = 'datalifecyclemanagementlabels@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
                ReadbackGetter       = 'Get-PurviewFilePlanPropertyDepartment'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
