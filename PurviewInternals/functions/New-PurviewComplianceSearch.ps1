function New-PurviewComplianceSearch {
    <#
    .SYNOPSIS
    Creates a Purview compliance search.

    .DESCRIPTION
    Runs New-ComplianceSearch through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ComplianceSearch. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewComplianceSearch -Name 'Invoice review' -ExchangeLocation 'owner@example.com' -ContentMatchQuery 'subject:invoice' -WhatIf

    Previews creation of the Compliance search without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string[]]$ExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$PublicFolderLocation,

        [string]$ContentMatchQuery,

        [string]$Description,

        [string]$Case,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank compliance search name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview compliance search')) {
            $change = @{
                CmdletName           = 'New-ComplianceSearch'
                Parameters           = $parameters
                RefererPath          = '/ediscovery'
                ClientPage           = 'ediscovery@scc'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewComplianceSearch'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'SearchId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
