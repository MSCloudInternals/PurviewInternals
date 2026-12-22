function Get-PurviewJournalRule {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$Name,

        [string]$TenantId
    )

    $journalRuleResponse = Invoke-PurviewAdminApiCommand -CmdletName 'Get-JournalRule' -RefererPath '/datalifecyclemanagement/exchange/journalrules' -ClientPage 'datalifecyclemanagementexchangejournalrules@datagovernance' -TenantId $TenantId -UseExchangeAdmin -PreserveJsonArray
    if (Test-PurviewComplianceAdminError -Response $journalRuleResponse) {
        throw 'Purview reported that Get-JournalRule failed.'
    }
    $journalRules = @(Get-PurviewComplianceAdminRecord -Response $journalRuleResponse)
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $journalRules = @($journalRules | Where-Object { $_.Name -like $Name -or $_.Identity -like $Name })
    }

    $transportConfigResponse = Invoke-PurviewAdminApiCommand -CmdletName 'Get-TransportConfig' -RefererPath '/datalifecyclemanagement/exchange/journalrules' -ClientPage 'datalifecyclemanagementexchangejournalrules@datagovernance' -TenantId $TenantId -UseExchangeAdmin
    $transportConfig = if ($transportConfigResponse.value) {
        @($transportConfigResponse.value | Select-Object -First 1)[0]
    }
    else {
        $null
    }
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
        VoicemailJournalingEnabled    = if ($transportConfig) { [bool]$transportConfig.VoicemailJournalingEnabled } else { $false }
        TransportConfig               = $transportConfig
        Raw                           = [pscustomobject]@{
            JournalRules    = $journalRuleResponse
            TransportConfig = $transportConfigResponse
        }
    }
}
