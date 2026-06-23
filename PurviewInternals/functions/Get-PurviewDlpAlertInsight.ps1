function Get-PurviewDlpAlertInsight {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$PolicyName,

        [string]$Workload,

        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpAlertAgentPolicyInsight' -TenantId $TenantId -Headers (Get-PurviewHomePageHeader -TenantId $TenantId)
    $insight = @($response.ResultData | Select-Object -First 1)[0]
    $policies = @($insight.Policies)

    if (-not [string]::IsNullOrWhiteSpace($PolicyName)) {
        $policies = @($policies | Where-Object { $_.PolicyName -like $PolicyName })
    }

    if (-not [string]::IsNullOrWhiteSpace($Workload)) {
        $policies = @($policies | Where-Object { $_.Workload -like $Workload })
    }

    $ruleCount = @($policies | ForEach-Object { @($_.Rules).Count } | Measure-Object -Sum)[0].Sum
    $alertCount = @($policies | Measure-Object -Property AlertsGenerated -Sum)[0].Sum

    return [pscustomobject]@{
        StartTime                = $insight.StartTime
        EndTime                  = $insight.EndTime
        FullFileEvidenceSettings = $insight.FullFileEvidenceSettings
        PolicyCount              = $policies.Count
        RuleCount                = $ruleCount
        TotalAlertsGenerated     = $alertCount
        Policies                 = $policies
        Raw                      = $response
    }
}
