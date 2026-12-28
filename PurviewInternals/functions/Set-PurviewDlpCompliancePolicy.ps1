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

    .PARAMETER InputObject
    A single DLP record or the response envelope returned by the getter.
    Pipe multiple records as separate pipeline items.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Set-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -EndpointDlpLocation All -Mode TestWithNotifications -WhatIf
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity', Position = 0)]
        [Alias('PolicyId', 'Guid', 'Name')]
        [string]$Identity,

        [Parameter(Position = 1)]
        [ValidateSet('Enable', 'Disable', 'TestWithNotifications', 'TestWithoutNotifications')]
        [string]$Mode,

        [Parameter(Position = 2)]
        [string]$Comment,

        [Parameter(Position = 3)]
        [int]$Priority,

        [Parameter(Position = 4)]
        [string[]]$EndpointDlpLocation,

        [Parameter(Position = 5)]
        [string[]]$AddEndpointDlpLocation,

        [Parameter(Position = 6)]
        [string[]]$RemoveEndpointDlpLocation,

        [Parameter(Position = 7)]
        [string[]]$EndpointDlpLocationException,

        [Parameter(Position = 8)]
        [string[]]$AddEndpointDlpLocationException,

        [Parameter(Position = 9)]
        [string[]]$RemoveEndpointDlpLocationException,

        [Parameter(Position = 10)]
        [string[]]$ExchangeLocation,

        [Parameter(Position = 11)]
        [string[]]$AddExchangeLocation,

        [Parameter(Position = 12)]
        [string[]]$RemoveExchangeLocation,

        [Parameter(Position = 13)]
        [string[]]$SharePointLocation,

        [Parameter(Position = 14)]
        [string[]]$AddSharePointLocation,

        [Parameter(Position = 15)]
        [string[]]$RemoveSharePointLocation,

        [Parameter(Position = 16)]
        [string[]]$OneDriveLocation,

        [Parameter(Position = 17)]
        [string[]]$AddOneDriveLocation,

        [Parameter(Position = 18)]
        [string[]]$RemoveOneDriveLocation,

        [Parameter(Position = 19)]
        [string[]]$TeamsLocation,

        [Parameter(Position = 20)]
        [string[]]$AddTeamsLocation,

        [Parameter(Position = 21)]
        [string[]]$RemoveTeamsLocation,

        [Parameter(Position = 22)]
        [hashtable]$AdditionalParameters,

        [Parameter(Position = 23)]
        [string]$TenantId,

        [switch]$PassThru,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [psobject]$InputObject
    )

    process {
        # Finish validating the envelope before dispatching its first target.
        $targets = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            Resolve-PurviewDlpMutationTarget -InputObject $InputObject -ResourceField 'PolicyId'
        }
        else {
            @{ Identity = $Identity; Record = $null }
        }

        $boundParameters = @{} + $PSBoundParameters
        $boundParameters.Remove('InputObject')
        foreach ($target in $targets) {
            $targetIdentity = $target.Identity
            $boundParameters.Identity = $targetIdentity
            $parameters = Get-PurviewDlpCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $boundParameters
            if ($parameters.Count -eq 1) {
                throw 'Specify at least one update parameter.'
            }

            $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview DLP compliance policy')) {
                Invoke-PurviewDlpComplianceChange -CmdletName 'Set-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $targetIdentity -InputRecord $target.Record
            }
        }
    }
}
