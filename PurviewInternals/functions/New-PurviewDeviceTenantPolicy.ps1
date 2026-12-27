function New-PurviewDeviceTenantPolicy {
    <#
    .SYNOPSIS
    Creates a Purview device tenant policy.

    .DESCRIPTION
    Runs New-DeviceTenantPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DeviceTenantPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewDeviceTenantPolicy -Name 'Corporate devices' -WhatIf

    Previews creation of the device tenant policy without writing changes.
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
            throw 'Specify a nonblank device tenant policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'ExchangeObjectId'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview device tenant policy')) {
            $change = @{
                CmdletName                     = 'New-DeviceTenantPolicy'
                Parameters                     = $parameters
                RefererPath                    = '/informationprotection'
                ClientPage                     = 'InformationProtection'
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewDeviceTenantPolicy'
                ReadbackIdentity               = $Name
                RequireCanonicalName           = $true
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
