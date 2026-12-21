function New-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Creates a Purview DLP compliance rule.

    .DESCRIPTION
    Runs New-DlpComplianceRule through the Purview Admin API after approval.
    WhatIf previews the operation without sending any requests.

    .PARAMETER Name
    Name of the DLP rule to create.

    .PARAMETER Policy
    Name or ID of the policy that owns the rule.

    .PARAMETER AdvancedRule
    Advanced rule JSON. PowerShell objects and arrays are serialized to JSON.

    .PARAMETER AdditionalParameters
    Extra parameters for New-DlpComplianceRule. Use the typed parameters for names exposed by this cmdlet.

    .PARAMETER PassThru
    Reads and returns the rule after an approved operation.

    .PARAMETER TenantId
    Target tenant ID. Defaults to the active connection.

    .EXAMPLE
    New-PurviewDlpComplianceRule -Name 'Devices Pilot Rule' -Policy 'Devices Pilot' -Comment 'Pilot rule' -WhatIf
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Policy,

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

    $parameters = Get-PurviewDlpCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters

    $connectionGuard = @{ Epoch = $script:purviewDisconnectEpoch; ConnectionRevision = $script:purviewConnectionRevision }
    if ($PSCmdlet.ShouldProcess($Name, 'Create Purview DLP compliance rule')) {
        Invoke-PurviewDlpComplianceChange -CmdletName 'New-DlpComplianceRule' -Parameters $parameters -TenantId $TenantId -ConnectionGuard $connectionGuard -PassThru:$PassThru -ReadbackIdentity $Name -ReadbackPolicy $Policy
    }
}
