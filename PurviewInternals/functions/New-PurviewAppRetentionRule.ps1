function New-PurviewAppRetentionRule {
    <#
    .SYNOPSIS
    Creates a Purview app retention rule.

    .DESCRIPTION
    Runs New-AppRetentionComplianceRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-AppRetentionComplianceRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewAppRetentionRule -Name 'Retain roster plans' -Policy 'Planner records' -RetentionDuration 365 -RetentionComplianceAction Keep -WhatIf

    Previews creation of the app retention rule without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$Comment,

        [Nullable[int]]$RetentionDuration,

        [string]$RetentionComplianceAction,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank app retention rule name.'
        }

        if ([string]::IsNullOrWhiteSpace($Policy)) {
            throw 'Specify a nonblank app retention policy identity.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview app retention rule')) {
            $change = @{
                CmdletName           = 'New-AppRetentionComplianceRule'
                Parameters           = $parameters
                RefererPath          = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                ClientPage           = 'datalifecyclemanagementretentionpolicies@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewAppRetentionRule'
                ExpectedPolicy       = $Policy
                RequirePolicyMatch   = $true
                PolicyOwnedRule      = $true
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = 'RuleId'
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
