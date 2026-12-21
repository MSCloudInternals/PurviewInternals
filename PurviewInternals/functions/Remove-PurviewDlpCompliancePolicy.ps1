function Remove-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Removes a Purview DLP compliance policy.

    .DESCRIPTION
    Runs Remove-DlpCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Identity
    Name or ID of the DLP policy to remove.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Remove-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [Alias('PolicyId', 'Guid', 'Name')]
        [string]$Identity,

        [string]$TenantId
    )

    $parameters = @{ Identity = $Identity }

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
    if ($PSCmdlet.ShouldProcess($Identity, 'Remove Purview DLP compliance policy')) {
        Invoke-PurviewDlpComplianceChange -CmdletName 'Remove-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard
    }
}
