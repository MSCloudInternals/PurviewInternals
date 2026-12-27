function New-PurviewDeviceConfigurationPolicy {
    <#
    .SYNOPSIS
    Creates a Purview device configuration policy.

    .DESCRIPTION
    Runs New-DeviceConfigurationPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DeviceConfigurationPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewDeviceConfigurationPolicy -Name 'Managed laptops' -WhatIf

    Previews creation of the device configuration policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [bool]$Enabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank device configuration policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'ExchangeObjectId'
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview device configuration policy')) {
            $change = @{
                CmdletName                     = 'New-DeviceConfigurationPolicy'
                Parameters                     = $parameters
                RefererPath                    = '/informationprotection'
                ClientPage                     = 'InformationProtection'
                TenantId                       = $TenantId
                ConnectionGuard                = $connectionGuard
                PassThru                       = $PassThru
                ReadbackGetter                 = 'Get-PurviewDeviceConfigurationPolicy'
                ReadbackIdentity               = $Name
                RequireCanonicalName           = $true
                RequireVerifiedAcknowledgement = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
