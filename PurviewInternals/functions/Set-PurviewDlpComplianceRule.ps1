function Set-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Updates a Purview DLP compliance rule.

    .DESCRIPTION
    Runs Set-DlpComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.
    Supply at least one property to update.

    .PARAMETER Identity
    Name or ID of the DLP rule to update.

    .PARAMETER AdvancedRule
    Advanced rule JSON. PowerShell objects and arrays are serialized to JSON.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-DlpComplianceRule. Use the typed parameters for names exposed by this cmdlet.

    .PARAMETER PassThru
    Reads and returns the rule after an approved operation.

    .PARAMETER InputObject
    A single DLP record or the response envelope returned by the getter.
    Pipe multiple records as separate pipeline items.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Set-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -ReportSeverityLevel Low -WhatIf
    #>
    [CmdletBinding(DefaultParameterSetName = 'Identity', SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Identity', Position = 0)]
        [Alias('RuleId', 'Guid', 'Name')]
        [string]$Identity,

        [Parameter(Position = 1)]
        [string]$Comment,

        [Parameter(Position = 2)]
        [bool]$Disabled,

        [Parameter(Position = 3)]
        [int]$Priority,

        [Parameter(Position = 4)]
        [object]$ContentContainsSensitiveInformation,

        [Parameter(Position = 5)]
        [object]$AdvancedRule,

        [Parameter(Position = 6)]
        [object]$EndpointDlpRestrictions,

        [Parameter(Position = 7)]
        [bool]$BlockAccess,

        [Parameter(Position = 8)]
        [ValidateSet('All', 'NotInOrganization')]
        [string]$BlockAccessScope,

        [Parameter(Position = 9)]
        [ValidateSet('None', 'Low', 'Medium', 'High')]
        [string]$ReportSeverityLevel,

        [Parameter(Position = 10)]
        [bool]$NotifyUser,

        [Parameter(Position = 11)]
        [object]$GenerateAlert,

        [Parameter(Position = 12)]
        [bool]$StopPolicyProcessing,

        [Parameter(Position = 13)]
        [hashtable]$AdditionalParameters,

        [Parameter(Position = 14)]
        [string]$TenantId,

        [switch]$PassThru,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [psobject]$InputObject
    )

    process {
        $targets = if ($PSCmdlet.ParameterSetName -eq 'InputObject') {
            if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [System.Collections.IDictionary]) {
                throw 'Supply a single DLP record or response envelope. Pipe records individually to process a collection.'
            }

            $identityProperties = @('Identity', 'Guid', 'RuleId', 'ImmutableId', 'Name', 'DisplayName')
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
                    if (Test-PurviewDlpAssignedIdentifier -Value $record.$property) {
                        [string]$record.$property
                        break
                    }
                }
                if (-not $recordIdentity) {
                    throw 'The DLP input contains a record without an identity.'
                }
                @{ Identity = $recordIdentity; Rule = $record }
            }
        }
        else {
            @{ Identity = $Identity; Rule = $null }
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
            if ($PSCmdlet.ShouldProcess($targetIdentity, 'Update Purview DLP compliance rule')) {
                Invoke-PurviewDlpComplianceChange -CmdletName 'Set-DlpComplianceRule' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $targetIdentity -InputRule $target.Rule
            }
        }
    }
}
