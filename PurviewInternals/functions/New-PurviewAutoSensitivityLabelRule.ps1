function New-PurviewAutoSensitivityLabelRule {
    <#
    .SYNOPSIS
    Creates a Purview auto-sensitivity label rule.

    .DESCRIPTION
    Runs New-AutoSensitivityLabelRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER ContentContainsSensitiveInformation
    Sensitive information conditions as JSON text, an object, or an array.

    .PARAMETER AdditionalParameters
    Extra parameters for New-AutoSensitivityLabelRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewAutoSensitivityLabelRule -Name 'Invoice identifiers' -Policy 'Classify invoices' -WhatIf

    Previews creation of the auto-labeling rule without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [string]$Comment,

        [object]$ContentContainsSensitiveInformation,

        [Nullable[bool]]$Disabled,

        [string]$Workload,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $expectedTenantId = [string](Resolve-PurviewSessionTenantId)
        $connectionGuard = @{
            Epoch              = $disconnectEpoch
            ConnectionRevision = $connectionRevision
            ConnectionTenantId = $expectedTenantId
        }
    }

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank auto-sensitivity label rule name.'
        }

        if ([string]::IsNullOrWhiteSpace($Policy)) {
            throw 'Specify a nonblank auto-sensitivity label policy identity.'
        }

        $jsonParameter = if ($ContentContainsSensitiveInformation -is [string]) {
            'ContentContainsSensitiveInformation'
        }
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -JsonParameter $jsonParameter

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview auto-sensitivity label rule')) {
            $change = @{
                CmdletName           = 'New-AutoSensitivityLabelRule'
                Parameters           = $parameters
                RefererPath          = '/informationprotection/autosensitivitylabeling'
                ClientPage           = 'autosensitivitylabeling@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackCmdlet       = 'Get-AutoSensitivityLabelRule'
                RequirePolicyMatch   = $true
                ExpectedPolicy       = $Policy
                PolicyOwnedRule      = $true
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
                ResourceIdProperty   = 'RuleId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
