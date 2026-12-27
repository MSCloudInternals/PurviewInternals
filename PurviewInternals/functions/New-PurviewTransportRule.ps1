function New-PurviewTransportRule {
    <#
    .SYNOPSIS
    Creates a Purview Exchange transport rule.

    .DESCRIPTION
    Runs New-TransportRule through the Purview Admin API. Use WhatIf to preview the operation.

    .PARAMETER AdditionalParameters
    Extra parameters for New-TransportRule. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the uniquely verified record after the command. Readback attempts are bounded.

    .EXAMPLE
    New-PurviewTransportRule -Name 'Invoice review' -Mode Audit -WhatIf

    Previews creation of the transport rule without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [int]$Priority,

        [ValidateSet('Enforce', 'Audit', 'AuditAndNotify')]
        [string]$Mode,

        [string]$Comments,

        [bool]$Enabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if (-not (Get-PurviewComplianceIdentifier -Value $Name)) {
            throw 'Specify a valid Exchange transport rule name.'
        }

        $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters
        $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant

        if ($PSCmdlet.ShouldProcess($Name, 'Create Purview Exchange transport rule')) {
            $change = @{
                CmdletName                   = 'New-TransportRule'
                ValidateWriteAcknowledgement = $true
                Parameters                   = $parameters
                RefererPath                  = '/mailflow/rules'
                ClientPage                   = 'MailFlowRules'
                UseExchangeAdmin             = $true
                ResourceIdProperty           = @('RuleId')
                TenantId                     = $TenantId
                ConnectionGuard              = $connectionGuard
                PassThru                     = $PassThru
                ReadbackGetter               = 'Get-PurviewTransportRule'
                VerifyReadbackName           = $true
                ReadbackIdentity             = $Name
                RequireCanonicalName         = $true
            }
            Invoke-PurviewComplianceAdminChange @change
        }
    }
}
