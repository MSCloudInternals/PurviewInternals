Describe 'Get-PurviewDlpAlertInsight report counts' {
    BeforeEach {
        Mock Get-PurviewHomePageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { throw 'Unexpected alert insight request.' }
    }

    It 'returns zero counts for <Shape>' -ForEach @(
        @{ Shape = 'an empty result'; Json = '{"ResultCode":200,"ResultData":[]}' }
        @{ Shape = 'an empty policy list'; Json = '{"ResultCode":200,"ResultData":[{"Policies":[]}]}' }
        @{ Shape = 'an absent policy list'; Json = '{"ResultCode":200,"ResultData":[{}]}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ FixtureJson = $Json } {
            param($FixtureJson)
            $script:alertInsightFixture = ConvertFrom-Json $FixtureJson
            Mock Invoke-PurviewRegisteredRoute { $script:alertInsightFixture } -ParameterFilter {
                $Name -eq 'GetDlpAlertAgentPolicyInsight'
            }

            $report = Get-PurviewDlpAlertInsight
            $report.PolicyCount | Should -Be 0
            $report.RuleCount | Should -Be 0
            $report.TotalAlertsGenerated | Should -Be 0
            $report.Policies | Should -HaveCount 0
            [object]::ReferenceEquals($report.Raw, $script:alertInsightFixture) | Should -BeTrue
        }
    }

    It 'counts only present rules and recalculates totals after filtering' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json @'
{
  "ResultCode": 200,
  "ErrorData": { "ErrorMessage": "" },
  "ResultData": [{
    "FullFileEvidenceSettings": { "FileEvidenceIsEnabled": true },
    "Policies": [
      {"PolicyName":"First","Workload":"Teams","AlertsGenerated":2},
      {"PolicyName":"Second","Workload":"SharePoint","AlertsGenerated":5,"Rules":[null,{"RuleName":"Synthetic"}]}
    ]
  }]
}
'@
        } -ParameterFilter { $Name -eq 'GetDlpAlertAgentPolicyInsight' }

        $result = Get-PurviewDlpAlertInsight
        $result.PolicyCount | Should -Be 2
        $result.RuleCount | Should -Be 1
        $result.TotalAlertsGenerated | Should -Be 7
        $result.FullFileEvidenceSettings.FileEvidenceIsEnabled | Should -BeTrue

        $empty = Get-PurviewDlpAlertInsight -Workload 'NoMatch'
        $empty.PolicyCount | Should -Be 0
        $empty.RuleCount | Should -Be 0
        $empty.TotalAlertsGenerated | Should -Be 0
        $empty.Policies | Should -HaveCount 0
    }

    It 'stops on an explicit service error even when Ignore is supplied without a caller try block' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest)
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    function script:Get-PurviewHomePageHeader { @{} }
                    function script:Invoke-PurviewRegisteredRoute {
                        param($Name, $TenantId, $Headers)
                        if ($Name -ne 'GetDlpAlertAgentPolicyInsight') { throw 'Unexpected fixture route.' }
                        [pscustomobject]@{
                            ResultCode = 500
                            ErrorData = [pscustomobject]@{ ErrorMessage = 'synthetic-insight-service-error' }
                            ResultData = @()
                        }
                    }
                }
                Get-PurviewDlpAlertInsight -ErrorAction Ignore
            }).AddArgument($manifest)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }

            $output | Should -BeNullOrEmpty
            $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewDlpAlertInsightUnavailable*'
            $failure.TargetObject | Should -BeNullOrEmpty
            (@($failure; $runner.Streams.Error; $runner.Runspace.SessionStateProxy.GetVariable('Error')) | Out-String) |
                Should -Not -Match 'synthetic-insight-service-error'
        }
        finally {
            $runner.Dispose()
        }
    }
}
