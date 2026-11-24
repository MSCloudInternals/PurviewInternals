function Get-PurviewDlpAlertInsight {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$PolicyName,

        [string]$Workload,

        [string]$TenantId
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpAlertAgentPolicyInsight' -TenantId $TenantId -Headers (Get-PurviewHomePageHeader -TenantId $TenantId)
    if (-not [string]::IsNullOrWhiteSpace([string]$response.ErrorData.ErrorMessage)) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [InvalidOperationException]::new('Purview reported an error for DLP alert insights. Check the report in the Purview portal and retry.'),
            'PurviewDlpAlertInsightUnavailable', 'InvalidResult', $null
        )
    }

    $insight = $response.ResultData | Where-Object { $null -ne $_ } | Select-Object -First 1
    $policies = @($insight.Policies | Where-Object { $null -ne $_ })

    if (-not [string]::IsNullOrWhiteSpace($PolicyName)) {
        $policies = @($policies | Where-Object { $_.PolicyName -like $PolicyName })
    }

    if (-not [string]::IsNullOrWhiteSpace($Workload)) {
        $policies = @($policies | Where-Object { $_.Workload -like $Workload })
    }

    $ruleCount = 0.0
    $alertCount = 0.0
    if ($policies.Count -gt 0) {
        $ruleCount = ($policies | ForEach-Object {
            @($_.Rules | Where-Object { $null -ne $_ }).Count
        } | Measure-Object -Sum).Sum
        $alertCount = ($policies | Measure-Object -Property AlertsGenerated -Sum).Sum
    }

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
