function New-PurviewCaseHoldRule {
    <#
    .SYNOPSIS
    Creates a Purview case hold rule.

    .DESCRIPTION
    Runs New-CaseHoldRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-CaseHoldRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewCaseHoldRule -Name 'Invoice hold' -Policy 'Invoice hold' -WhatIf

    Previews creation of the case hold rule without writing changes.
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

        [string]$ContentMatchQuery,

        [bool]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank case hold rule name.'
        }

        if (-not (Get-PurviewComplianceIdentifier -Value $Policy)) {
            throw 'Specify a valid parent policy name or assigned identity.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter @('PolicyId', 'PolicyGuid', 'PolicyName', 'RuleId')
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview case hold rule')) {
            $change = @{
                CmdletName                    = 'New-CaseHoldRule'
                Parameters                    = $parameters
                RefererPath                   = '/ediscovery'
                ClientPage                    = 'eDiscovery'
                TenantId                      = $TenantId
                ConnectionGuard               = $connectionGuard
                PassThru                      = $PassThru
                ReadbackGetter                = 'Get-PurviewCaseHoldRule'
                ExpectedPolicy                = $Policy
                RequirePolicyMatch            = $true
                PolicyOwnedRule               = $true
                VerifyReadbackName            = $true
                ReadbackIdentity              = $Name
                ResourceIdProperty            = 'RuleId'
                RequireCanonicalName          = $true
                ValidateWriteAcknowledgement  = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
