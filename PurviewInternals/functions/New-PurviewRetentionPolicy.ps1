function New-PurviewRetentionPolicy {
    <#
    .SYNOPSIS
    Creates a Purview retention policy.

    .DESCRIPTION
    Runs New-RetentionCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-RetentionCompliancePolicy. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Comment,

        [Nullable[bool]]$Enabled,

        [string[]]$ExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$OneDriveLocation,

        [string[]]$ModernGroupLocation,

        [string[]]$AdaptiveScopeLocation,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank retention policy name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

        $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview retention policy')) {
            $change = @{
                CmdletName         = 'New-RetentionCompliancePolicy'
                Parameters         = $parameters
                RefererPath        = '/datalifecyclemanagement/microsoft365/retentionpolicies'
                ClientPage         = 'datalifecyclemanagementretentionpolicies@mip'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-RetentionCompliancePolicy'
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'PolicyId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
