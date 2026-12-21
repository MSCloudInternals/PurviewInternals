function Set-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Updates a Purview DLP compliance policy.

    .DESCRIPTION
    Runs Set-DlpCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the DLP policy to update.

    .PARAMETER Mode
    Deployment or simulation mode.

    .PARAMETER EndpointDlpLocation
    Endpoint DLP device locations. Use All to target all devices.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-DlpCompliancePolicy. Use the typed parameters for names exposed by this cmdlet.

    .PARAMETER PassThru
    Reads and returns the policy after an approved operation.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Set-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -EndpointDlpLocation All -Mode TestWithNotifications -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('PolicyId', 'Guid', 'Name', 'DisplayName')]
        [string]$Identity,

        [ValidateSet('Enable', 'Disable', 'TestWithNotifications', 'TestWithoutNotifications')]
        [string]$Mode,

        [string]$Comment,

        [int]$Priority,

        [string[]]$EndpointDlpLocation,

        [string[]]$AddEndpointDlpLocation,

        [string[]]$RemoveEndpointDlpLocation,

        [string[]]$EndpointDlpLocationException,

        [string[]]$AddEndpointDlpLocationException,

        [string[]]$RemoveEndpointDlpLocationException,

        [string[]]$ExchangeLocation,

        [string[]]$AddExchangeLocation,

        [string[]]$RemoveExchangeLocation,

        [string[]]$SharePointLocation,

        [string[]]$AddSharePointLocation,

        [string[]]$RemoveSharePointLocation,

        [string[]]$OneDriveLocation,

        [string[]]$AddOneDriveLocation,

        [string[]]$RemoveOneDriveLocation,

        [string[]]$TeamsLocation,

        [string[]]$AddTeamsLocation,

        [string[]]$RemoveTeamsLocation,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $parameters = Get-PurviewDlpCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        if ($parameters.Count -eq 1) {
            throw 'Specify at least one update parameter.'
        }

        $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
        if ($PSCmdlet.ShouldProcess($Identity, 'Update Purview DLP compliance policy')) {
            Invoke-PurviewDlpComplianceChange -CmdletName 'Set-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $Identity
        }
    }
}
