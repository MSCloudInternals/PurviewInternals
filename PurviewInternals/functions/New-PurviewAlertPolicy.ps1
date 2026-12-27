function New-PurviewAlertPolicy {
    <#
    .SYNOPSIS
    Creates a Purview alert policy.

    .DESCRIPTION
    Runs New-ProtectionAlert through the Purview Admin API after approval.
    WhatIf previews the operation without sending a request.

    .PARAMETER AdditionalParameters
    Extra parameters for New-ProtectionAlert. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the verified record after the change.

    .EXAMPLE
    New-PurviewAlertPolicy -Name 'Bulk downloads' -Severity Medium -Operation 'FileDownloaded' -WhatIf

    Previews creation of the alert policy without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [string]$Category = 'Others',

        [string[]]$Operation,

        [string]$ThreatType,

        [ValidateSet('None', 'SimpleAggregation', 'CustomAggregation')]
        [string]$AggregationType,

        [ValidateSet('Low', 'Medium', 'High', 'Informational')]
        [string]$Severity,

        [string[]]$NotifyUser,

        [Nullable[bool]]$NotificationEnabled,

        [Nullable[int]]$Threshold,

        [Nullable[int]]$TimeWindow,

        [string]$Filter,

        [string]$Comment,

        [Nullable[bool]]$Disabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            throw 'Specify a nonblank alert policy name.'
        }

        $boundParameters = @{} + $PSBoundParameters
        $boundParameters.Category = $Category
        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $boundParameters

        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId
        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview alert policy')) {
            $change = @{
                CmdletName         = 'New-ProtectionAlert'
                Parameters         = $parameters
                RefererPath        = '/alerts/policies'
                ClientPage         = 'alertpolicies@scc'
                TenantId           = $TenantId
                ConnectionGuard    = $connectionGuard
                PassThru           = $PassThru
                ReadbackCmdlet     = 'Get-ProtectionAlert'
                ReadbackIdentity   = $Name
                ResourceIdProperty = 'PolicyId'
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
