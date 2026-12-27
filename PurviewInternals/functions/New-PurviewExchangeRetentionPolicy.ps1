function New-PurviewExchangeRetentionPolicy {
    <#
    .SYNOPSIS
    Creates an Exchange retention policy.

    .DESCRIPTION
    Runs New-RetentionPolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RetentionPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewExchangeRetentionPolicy -Name 'Mailbox archive' -RetentionPolicyTagLinks 'Finance archive' -WhatIf

    Previews creation of the Exchange retention policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) }, ErrorMessage = "Retention policy tag links must be nonblank.")]
        [string[]]$RetentionPolicyTagLinks,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank Exchange retention policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Exchange retention policy')) {
            $change = @{
                CmdletName           = 'New-RetentionPolicy'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/exchange/retentionpolicies'
                ClientPage           = 'datalifecyclemanagementexchangeretentionpolicies@datagovernance'
                UseExchangeAdmin     = $true
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewExchangeRetentionPolicy'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'ExchangeObjectId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
