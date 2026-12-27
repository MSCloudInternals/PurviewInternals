function New-PurviewSupervisoryReviewRule {
    <#
    .SYNOPSIS
    Creates a Purview supervisory review rule.

    .DESCRIPTION
    Runs New-SupervisoryReviewRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-SupervisoryReviewRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewSupervisoryReviewRule -Name 'Sample trades' -Policy 'Trade review' -SamplingRate 10 -WhatIf

    Previews creation of the supervisory review rule without writing changes.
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

        [Nullable[int]]$SamplingRate,

        [string]$Condition,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank supervisory review rule name.'
        }

        if ([string]::IsNullOrWhiteSpace($Policy)) {
            throw 'Specify a nonblank supervisory review policy identity.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview supervisory review rule')) {
            $change = @{
                CmdletName           = 'New-SupervisoryReviewRule'
                Parameters           = $parameters
                RefererPath          = '/settings/application-settings/cc'
                ClientPage           = 'settings_appview@scc-runtime'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewSupervisoryReviewRule'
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
