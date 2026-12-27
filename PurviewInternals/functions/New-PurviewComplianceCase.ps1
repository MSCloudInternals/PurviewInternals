function New-PurviewComplianceCase {
    <#
    .SYNOPSIS
    Creates a Purview compliance case.

    .DESCRIPTION
    Runs New-ComplianceCase through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ComplianceCase. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewComplianceCase -Name 'Invoice dispute' -WhatIf

    Previews creation of the Compliance case without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Description,

        [string]$CaseType,

        [string]$ExternalId,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank compliance case name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview compliance case')) {
            $change = @{
                CmdletName           = 'New-ComplianceCase'
                Parameters           = $parameters
                RefererPath          = '/ediscovery'
                ClientPage           = 'ediscovery@scc'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewComplianceCase'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'CaseId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
