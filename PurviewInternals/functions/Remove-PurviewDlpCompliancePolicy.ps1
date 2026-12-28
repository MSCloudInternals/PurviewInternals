function Remove-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Removes a Purview DLP compliance policy.

    .DESCRIPTION
    Runs Remove-DlpCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Identity
    Name or ID of the DLP policy to remove.

    .PARAMETER InputObject
    A single DLP record or the response envelope returned by the getter.
    Pipe multiple records as separate pipeline items.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Remove-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -WhatIf
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity', Position = 0)]
        [Alias('PolicyId', 'Guid', 'Name')]
        [string]$Identity,

        [Parameter(Position = 1)]
        [string]$TenantId,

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

        foreach ($target in $targets) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity }

            $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview DLP compliance policy')) {
                Invoke-PurviewDlpComplianceChange -CmdletName 'Remove-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard
            }
        }
    }
}
