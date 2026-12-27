function New-PurviewHoldCompliancePolicy {
    <#
    .SYNOPSIS
    Creates a Purview hold compliance policy.

    .DESCRIPTION
    Runs New-HoldCompliancePolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-HoldCompliancePolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewHoldCompliancePolicy -Name 'Invoice hold' -WhatIf

    Previews creation of the hold Compliance policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [Nullable[bool]]$Enabled,

        [string[]]$ExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$ModernGroupLocation,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank hold compliance policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview hold compliance policy')) {
            $change = @{
                CmdletName           = 'New-HoldCompliancePolicy'
                Parameters           = $parameters
                RefererPath          = '/ediscovery'
                ClientPage           = 'ediscovery@scc'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewHoldCompliancePolicy'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'PolicyId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
