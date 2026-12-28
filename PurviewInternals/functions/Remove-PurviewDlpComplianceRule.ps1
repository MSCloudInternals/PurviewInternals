function Remove-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Removes a Purview DLP compliance rule.

    .DESCRIPTION
    Runs Remove-DlpComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Identity
    Name or ID of the DLP rule to remove.

    .PARAMETER InputObject
    A single DLP record or the response envelope returned by the getter.
    Pipe multiple records as separate pipeline items.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Remove-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -WhatIf
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity', Position = 0)]
        [Alias('RuleId', 'Guid', 'Name')]
        [string]$Identity,

        [Parameter(Position = 1)]
        [string]$TenantId,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [psobject]$InputObject
    )

    process {
        # Finish validating the envelope before dispatching its first target.
        $targets = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            Resolve-PurviewDlpMutationTarget -InputObject $InputObject -ResourceField 'RuleId'
        }
        else {
            @{ Identity = $Identity; Record = $null }
        }

        foreach ($target in $targets) {
            $targetIdentity = $target.Identity
            $parameters = @{ Identity = $targetIdentity }

            $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview DLP compliance rule')) {
                Invoke-PurviewDlpComplianceChange -CmdletName 'Remove-DlpComplianceRule' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard
            }
        }
    }
}
