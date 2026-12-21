function New-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Creates a Purview DLP compliance policy.

    .DESCRIPTION
    Runs New-DlpCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Name
    Name of the DLP policy to create.

    .PARAMETER Mode
    Deployment or simulation mode. Defaults to Enable.

    .PARAMETER EndpointDlpLocation
    Endpoint DLP device locations. Use All to target all devices.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DlpCompliancePolicy. Use the typed parameters for names exposed by this cmdlet.

    .PARAMETER PassThru
    Reads and returns the policy after an approved operation.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    New-PurviewDlpCompliancePolicy -Name 'Devices Pilot' -EndpointDlpLocation All -Mode TestWithoutNotifications -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [ValidateSet('Enable', 'Disable', 'TestWithNotifications', 'TestWithoutNotifications')]
        [string]$Mode = 'Enable',

        [string]$Comment,

        [int]$Priority,

        [string[]]$EndpointDlpLocation,

        [string[]]$EndpointDlpLocationException,

        [string[]]$ExchangeLocation,

        [string[]]$ExchangeLocationException,

        [string[]]$SharePointLocation,

        [string[]]$SharePointLocationException,

        [string[]]$OneDriveLocation,

        [string[]]$OneDriveLocationException,

        [string[]]$TeamsLocation,

        [string[]]$TeamsLocationException,

        [string[]]$ModernGroupLocation,

        [string[]]$ModernGroupLocationException,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    $parameters = Get-PurviewDlpCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
    $parameters.Mode = $Mode

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview DLP compliance policy')) {
        Invoke-PurviewDlpComplianceChange -CmdletName 'New-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $Name
    }
}
