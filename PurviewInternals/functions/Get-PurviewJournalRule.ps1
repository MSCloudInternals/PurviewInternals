function Get-PurviewJournalRule {
    <#
    .SYNOPSIS
    Gets journal rules from Purview.

    .EXAMPLE
    Get-PurviewJournalRule -Name 'Journal invoices'

    Returns matching journal rules for the supplied name.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $connectionGuard = Get-PurviewComplianceConnectionGuard -TenantId $TenantId -TrackActiveTenant
    $request = @{
        RefererPath      = '/datalifecyclemanagement/exchange/journalrules'
        ClientPage       = 'datalifecyclemanagementexchangejournalrules@datagovernance'
        TenantId         = if ([string]::IsNullOrWhiteSpace($TenantId)) { $connectionGuard.ConnectionTenantId } else { $TenantId }
        UseExchangeAdmin = $true
    }
    Assert-PurviewConnectionNotDisconnected @connectionGuard
    $journalRuleResponse = Invoke-PurviewAdminApiCommand @request -CmdletName 'Get-JournalRule' -PreserveJsonArray
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if (Test-PurviewComplianceAdminError -Response $journalRuleResponse) {
        throw 'Purview reported that Get-JournalRule failed.'
    }
    $journalRules = @(Get-PurviewComplianceAdminRecord -Response $journalRuleResponse -ResourceIdProperty 'RuleId')
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $journalRules = @($journalRules | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
    }

    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    $transportConfigResponse = Invoke-PurviewAdminApiCommand @request -CmdletName 'Get-TransportConfig' -PreserveJsonArray
    Assert-PurviewConnectionNotDisconnected @connectionGuard -AfterDispatch
    if (Test-PurviewComplianceAdminError -Response $transportConfigResponse) {
        throw 'Purview reported that Get-TransportConfig failed.'
    }
    $configs = @(Resolve-PurviewRecordCollection -Response $transportConfigResponse -RequireValueArray `
            -RecordProperties 'JournalingReportNdrTo', 'VoicemailJournalingEnabled' `
            -AdditionalEnvelopeIdentityProperties @(
                Get-PurviewComplianceStableIdentityField
                Get-PurviewComplianceRecordOwnershipField
                Get-PurviewComplianceRecordDisplayField
            ))
    if ($configs.Count -gt 1) { throw 'Ambiguous configuration response.' }
    $transportConfig = $configs[0]
    $alternateMailbox = if ($transportConfig -and $transportConfig.JournalingReportNdrTo -and $transportConfig.JournalingReportNdrTo -ne '<>') {
        [string]$transportConfig.JournalingReportNdrTo
    }
    else {
        $null
    }

    return [pscustomobject]@{
        JournalRules                  = $journalRules
        RuleCount                     = $journalRules.Count
        HasRules                      = $journalRules.Count -gt 0
        AlternateJournalingMailbox    = $alternateMailbox
        HasAlternateJournalingMailbox = -not [string]::IsNullOrWhiteSpace($alternateMailbox)
        VoicemailJournalingEnabled    = $true -eq (ConvertFrom-PurviewBooleanValue $transportConfig.VoicemailJournalingEnabled)
        TransportConfig               = $transportConfig
        Raw                           = [pscustomobject]@{
            JournalRules    = $journalRuleResponse
            TransportConfig = $transportConfigResponse
        }
    }
}
