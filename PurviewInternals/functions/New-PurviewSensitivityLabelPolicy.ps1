function New-PurviewSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Creates a Purview sensitivity label policy.

    .DESCRIPTION
    Runs New-LabelPolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-LabelPolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string[]]$Labels,

        [string[]]$ExchangeLocation,

        [string[]]$ModernGroupLocation,

        [string]$Comment,

        [string[]]$Settings,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank sensitivity label policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

        $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview sensitivity label policy')) {
            $change = @{
                CmdletName         = 'New-LabelPolicy'
                Parameters         = $parameters
                RefererPath        = '/informationprotection/labelpolicies'
                ClientPage         = 'informationprotectionlabelpolicies@mip'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-LabelPolicy'
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'PolicyId', 'LabelPolicyId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
