function New-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Creates a Purview auto-sensitivity label policy.

    .DESCRIPTION
    Runs New-AutoSensitivityLabelPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-AutoSensitivityLabelPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewAutoSensitivityLabelPolicy -Name 'Classify invoices' -ApplySensitivityLabel 'Confidential' -Mode TestWithoutNotifications -ExchangeLocation 'owner@example.com' -WhatIf

    Previews creation of the auto-labeling policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ApplySensitivityLabel,

        [ValidateSet('TestWithoutNotifications', 'TestWithNotifications', 'Enable', 'Disable')]
        [string]$Mode,

        [string]$Comment,

        [string[]]$ExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$OneDriveLocation,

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
            throw 'Specify a nonblank auto-sensitivity label policy name.'
        }

        if ([string]::IsNullOrWhiteSpace($ApplySensitivityLabel)) {
            throw 'Specify a nonblank sensitivity label identity.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview auto-sensitivity label policy')) {
            $change = @{
                CmdletName           = 'New-AutoSensitivityLabelPolicy'
                Parameters           = $parameters
                RefererPath          = '/informationprotection/autosensitivitylabeling'
                ClientPage           = 'autosensitivitylabeling@mip'
                TenantId             = $TenantId
                ConnectionGuard      = $connectionGuard
                PassThru             = $PassThru
                ReadbackCmdlet       = 'Get-AutoSensitivityLabelPolicy'
                ReadbackIdentity     = $Name
                RequireCanonicalName = $true
                ResourceIdProperty   = 'PolicyId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
