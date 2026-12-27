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
        $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpAlertAgentPolicyInsight' -TenantId $TenantId -Headers $headers -ErrorAction Stop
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
    $failedStatus = $false
    $hasServiceError = $false
    if ($response -is [pscustomobject]) {
        $resultData = $response.PSObject.Properties['ResultData'].Value
        $httpStatus = [System.Net.HttpStatusCode]::OK
        $failedStatus = [Enum]::TryParse([System.Net.HttpStatusCode], [string]$response.ResultCode, $true, [ref]$httpStatus) -and
            [int]$httpStatus -ge 400 -and [int]$httpStatus -lt 600
        $hasServiceError = -not [string]::IsNullOrWhiteSpace([string]$response.ErrorData.ErrorMessage)
    }

    # Older success envelopes may omit ResultCode. An empty ResultData array is still a report.
    $insight = $resultData | Where-Object { $null -ne $_ } | Select-Object -First 1
    $validResult = ($resultData -is [array] -or $resultData -is [pscustomobject]) -and
        ($null -eq $insight -or $insight -is [pscustomobject])
    if (-not $validResult -or $failedStatus -or $hasServiceError) {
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
