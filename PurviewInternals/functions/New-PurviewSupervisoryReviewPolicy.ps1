function New-PurviewSupervisoryReviewPolicy {
    <#
    .SYNOPSIS
    Creates a Purview supervisory review policy.

    .DESCRIPTION
    Runs New-SupervisoryReviewPolicyV2 through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-SupervisoryReviewPolicyV2. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewSupervisoryReviewPolicy -Name 'Trade review' -Reviewers 'reviewer@example.com' -WhatIf

    Previews creation of the supervisory review policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [ValidateScript({ -not [string]::IsNullOrWhiteSpace($_) }, ErrorMessage = "Reviewer values must be nonblank.")]
        [string[]]$Reviewers,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank supervisory review policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter @('AddReviewers', 'RemoveReviewers')
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview supervisory review policy')) {
            $change = @{
                CmdletName           = 'New-SupervisoryReviewPolicyV2'
                Parameters           = $parameters
                RefererPath          = '/settings/application-settings/cc'
                ClientPage           = 'settings_appview@scc-runtime'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackGetter       = 'Get-PurviewSupervisoryReviewPolicy'
                VerifyReadbackName   = $true
                ReadbackIdentity     = $Name
                ResourceIdProperty   = @('PolicyId', 'PolicyGuid')
                RequireCanonicalName = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
