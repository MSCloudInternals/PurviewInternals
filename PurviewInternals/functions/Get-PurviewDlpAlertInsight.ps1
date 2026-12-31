function Get-PurviewDlpAlertInsight {
    <#
    .SYNOPSIS
    Gets DLP alert insights from Purview.

    .EXAMPLE
    Get-PurviewDlpAlertInsight -PolicyName 'Finance DLP policy'

    Retrieves alert counts for the specified policy.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$PolicyName,

        [string]$Workload,

        [string]$TenantId
    )

    try {
        $headers = Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId -ErrorAction Stop
        $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpAlertAgentPolicyInsight' -TenantId $TenantId -Headers $headers `
            -RequireHttp200 -ValidateJsonMemberNames -ErrorAction Stop
    }
    catch {
        $errorId = ($_.FullyQualifiedErrorId -split ',', 2)[0]
        if ($_.Exception -is [OperationCanceledException] -and
            $errorId -cin @('PurviewPortalDisconnected', 'PurviewPortalConnectionChanged')) {
            $ErrorActionPreference = 'Stop'
            throw $_
        }
        $response = $null
    }

    $resultData = $null
    if ($response -is [pscustomobject]) { $resultData = $response.ResultData }

    # Older success envelopes may omit ResultCode. An empty ResultData array is still a report.
    $insight = $null
    $validResult = $false
    if ($resultData -is [array] -or $resultData -is [System.Management.Automation.PSCustomObject]) {
        # A report has one time window. Selecting the first of several reports loses data.
        $reports = @($resultData)
        if ($reports.Count -eq 1) { $insight = $reports[0] }
        $validResult = $reports.Count -eq 0 -or $insight -is [System.Management.Automation.PSCustomObject]
        try {
            # Only an empty envelope can report no content (204).
            $invalid = 'Incomplete DLP insight report.'
            Assert-PurviewPolicyCompletion -Payload $response -RecordCount $reports.Count `
                -Envelope:($reports.Count -eq 0) -StrictCounts -Invalid $invalid
            if ($null -ne $insight) {
                Assert-PurviewPolicyCompletion -Payload $insight -RecordCount 1 -StrictCounts -Invalid $invalid
            }
        }
        catch {
            $validResult = $false
        }
    }

    # Validate the entire report before filtering. Policy status is not a report error.
    if ($validResult) {
        $envelope = $response | Select-Object -Property * -ExcludeProperty ResultData
        $report = $insight | Select-Object -Property * -ExcludeProperty Policies
        if ($null -ne $insight.Policies -and $insight.Policies -isnot [array]) { $validResult = $false }
        # Measure-Object returns a Double. Every filtered subtotal must remain exact.
        $remaining = 9007199254740991L
        foreach ($policy in $insight.Policies) {
            if ($policy -isnot [System.Management.Automation.PSCustomObject] -or
                ($policy.AlertsGenerated -isnot [int] -and $policy.AlertsGenerated -isnot [long]) -or
                $policy.AlertsGenerated -lt 0 -or $policy.AlertsGenerated -gt $remaining -or
                ($null -ne $policy.Rules -and $policy.Rules -isnot [array])) {
                $validResult = $false
                break
            }
            $remaining -= $policy.AlertsGenerated
            foreach ($rule in $policy.Rules) {
                if ($null -ne $rule -and $rule -isnot [System.Management.Automation.PSCustomObject]) {
                    $validResult = $false
                    break
                }
            }
        }
    }
    if (-not $validResult -or (Test-PurviewComplianceAdminError -Response $envelope) -or
        (Test-PurviewComplianceAdminError -Response $report)) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [InvalidOperationException]::new('Purview did not return a usable DLP alert insight report. Check the Purview connection and the report in the portal, then retry.'),
            'PurviewDlpAlertInsightUnavailable', 'InvalidResult', $null
        )
    }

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
