function New-PurviewAppRetentionPolicy {
    <#
    .SYNOPSIS
    Creates a Purview app retention policy.

    .DESCRIPTION
    Runs New-AppRetentionCompliancePolicy through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER ExchangeLocation
    The Exchange mailbox locations to include in the policy.

    .PARAMETER RestrictiveRetention
    Specifies whether to enable restrictive retention for the policy. Supply $true or $false to set it explicitly.

    .PARAMETER AdditionalParameters
    Extra parameters for New-AppRetentionCompliancePolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewAppRetentionPolicy -Name 'Planner records' -Applications 'User:MicrosoftPlanner' -ExchangeLocation 'owner@example.com' -RestrictiveRetention $false -WhatIf

    Previews a policy for one account. Configure the retention duration separately with New-PurviewAppRetentionRule.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [Nullable[bool]]$Enabled,

        [string[]]$Applications,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru,

        [string[]]$ExchangeLocation,

        [Nullable[bool]]$RestrictiveRetention
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank app retention policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview app retention policy')) {
            $change = @{
                CmdletName           = 'New-AppRetentionCompliancePolicy'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/retention'
                ClientPage           = 'datalifecyclemanagementretentionpolicies@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewAppRetentionPolicy'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'PolicyId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
