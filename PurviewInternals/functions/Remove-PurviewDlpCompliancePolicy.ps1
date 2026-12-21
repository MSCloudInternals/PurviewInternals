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
        $identities = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [System.Collections.IDictionary]) {
                throw 'Supply a single DLP record or response envelope. Pipe records individually to process a collection.'
            }

            $identityProperties = @('Identity', 'Guid', 'PolicyId', 'ImmutableId', 'Name', 'DisplayName')
            $properties = if ($InputObject -is [System.Collections.IDictionary]) { $InputObject.Keys } else { $InputObject.PSObject.Properties.Name }
            $envelopeProperties = @('ResultData', 'value') | Where-Object { $_ -in $properties }
            if (@($envelopeProperties).Count -gt 1 -or
                ($envelopeProperties -and ($identityProperties | Where-Object { $_ -in $properties }))) {
                throw 'Ambiguous DLP input. Supply a record with identity properties or an envelope containing records.'
            }

            $records = if ($envelopeProperties) {
                $collection = $InputObject.$envelopeProperties
                if ($null -ne $collection -and $collection -isnot [System.Collections.IList]) {
                    throw 'A DLP response envelope must contain a collection of records.'
                }
                $collection
            }
            else {
                $InputObject
            }
            foreach ($record in $records) {
                if ($record -is [System.Collections.IEnumerable] -and $record -isnot [System.Collections.IDictionary]) {
                    throw 'A DLP response envelope must contain individual records.'
                }
                if ($envelopeProperties) {
                    $recordProperties = if ($record -is [System.Collections.IDictionary]) { $record.Keys } else { $record.PSObject.Properties.Name }
                    if ('ResultData' -in $recordProperties -or 'value' -in $recordProperties) {
                        throw 'A DLP response envelope must contain records, not nested envelopes.'
                    }
                }
                $recordIdentity = foreach ($property in $identityProperties) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$record.$property)) {
                        [string]$record.$property
                        break
                    }
                }
                if (-not $recordIdentity) {
                    throw 'The DLP input contains a record without an identity.'
                }
                $recordIdentity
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
