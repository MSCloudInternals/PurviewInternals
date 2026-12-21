function Remove-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Removes a Purview DLP compliance policy.

    .DESCRIPTION
    Runs Remove-DlpCompliancePolicy through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Identity
    Name or ID of the DLP policy to remove.

    .PARAMETER ResultData
    Records supplied by the unfiltered getter's response.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Remove-PurviewDlpCompliancePolicy -Identity 'Devices Pilot' -WhatIf
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'Identity', Position = 0)]
        [Alias('PolicyId', 'Guid', 'Name', 'DisplayName')]
        [string]$Identity,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'Response')]
        [Alias('value')]
        [AllowEmptyCollection()]
        [object[]]$ResultData,

        [Parameter(Position = 1)]
        [string]$TenantId
    )

    process {
        # The unfiltered getter preserves the service envelope for direct callers.
        $identities = if ($PSCmdlet.ParameterSetName -eq 'Response') {
            foreach ($record in $ResultData) {
                $recordIdentity = @($record.Identity, $record.PolicyId, $record.Guid, $record.Name, $record.DisplayName) |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1
                if ([string]::IsNullOrWhiteSpace($recordIdentity)) {
                    throw 'The DLP response contains a record without an identity.'
                }
                [string]$recordIdentity
            }
        }
        else {
            $Identity
        }

        foreach ($targetIdentity in $identities) {
            $parameters = @{ Identity = $targetIdentity }

            $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Remove Purview DLP compliance policy')) {
                Invoke-PurviewDlpComplianceChange -CmdletName 'Remove-DlpCompliancePolicy' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard
            }
        }
    }
}
