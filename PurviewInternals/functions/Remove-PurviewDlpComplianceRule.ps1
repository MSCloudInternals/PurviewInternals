function Remove-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Removes a Purview DLP compliance rule.

    .DESCRIPTION
    Runs Remove-DlpComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Identity
    Name or ID of the DLP rule to remove.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Remove-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [Alias('RuleId', 'Guid', 'Name')]
        [string]$Identity,

        [string]$TenantId
    )

    $parameters = @{ Identity = $Identity }

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
    if ($PSCmdlet.ShouldProcess($Identity, 'Remove Purview DLP compliance rule')) {
        Invoke-PurviewDlpComplianceChange -CmdletName 'Remove-DlpComplianceRule' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard
    }
}
