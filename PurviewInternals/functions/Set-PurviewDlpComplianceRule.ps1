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

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    Set-PurviewDlpComplianceRule -Identity 'Devices Pilot Rule' -ReportSeverityLevel Low -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('RuleId', 'Guid', 'Name', 'DisplayName')]
        [string]$Identity,

        [string]$Comment,

        [bool]$Disabled,

        [int]$Priority,

        [object]$ContentContainsSensitiveInformation,

        [object]$AdvancedRule,

        [object]$EndpointDlpRestrictions,

        [bool]$BlockAccess,

        [ValidateSet('All', 'NotInOrganization')]
        [string]$BlockAccessScope,

        [ValidateSet('None', 'Low', 'Medium', 'High')]
        [string]$ReportSeverityLevel,

        [bool]$NotifyUser,

        [object]$GenerateAlert,

        [bool]$StopPolicyProcessing,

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
        if ($PSCmdlet.ShouldProcess($Identity, 'Update Purview DLP compliance rule')) {
            Invoke-PurviewDlpComplianceChange -CmdletName 'Set-DlpComplianceRule' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $Identity
        }
    }
}
