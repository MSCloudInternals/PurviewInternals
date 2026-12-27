function Set-PurviewTransportJournalingConfig {
    <#
    .SYNOPSIS
    Updates the Exchange transport journaling configuration.

    .PARAMETER JournalingReportNdrTo
    The destination for undeliverable journal reports.

    .PARAMETER VoicemailJournalingEnabled
    Whether Exchange journals voicemail messages.

    .PARAMETER AdditionalParameters
    Extra parameters for Set-TransportConfig. Use the typed parameters for exposed fields.

    .PARAMETER PassThru
    Returns the unique configuration record from Get-TransportConfig after verifying the supplied journaling settings.

    .EXAMPLE
    Set-PurviewTransportJournalingConfig -JournalingReportNdrTo 'reports@example.com' -WhatIf

    Previews the change to the transport journaling config without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [string]$JournalingReportNdrTo,

        [bool]$VoicemailJournalingEnabled,

        [hashtable]$AdditionalParameters,

        [string]$TenantId,

        [switch]$PassThru
    )

    $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $parameters = Get-PurviewComplianceCommandParameter -Command $PSCmdlet.MyInvocation.MyCommand -BoundParameters $PSBoundParameters -ReservedParameter 'ExcludeServiceTypeHeader'
    if ($parameters.psbase.Count -eq 0) {
        throw 'Specify at least one update parameter.'
    }

    if ($PSCmdlet.ShouldProcess('Exchange transport configuration', 'Update journaling settings')) {
        $change = @{
            CmdletName              = 'Set-TransportConfig'
            Parameters              = $parameters
            RefererPath             = '/datagovernance/journaling'
            ClientPage              = 'Journaling'
            UseExchangeAdmin        = $true
            TenantId                = $TenantId
            ConnectionGuard         = $connectionGuard
            PassThru                = $PassThru
            ReadbackCmdlet          = 'Get-TransportConfig'
            ReadbackTransportConfig = $true
        }
        Invoke-PurviewComplianceAdminChange @change
    }
}
