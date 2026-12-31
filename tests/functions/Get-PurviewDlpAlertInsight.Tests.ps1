[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The test runner reads fixture state from its isolated runspace after the command terminates.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Some fixture arguments are accepted for compatibility with the replaced commands.')]
param()

Describe 'Get-PurviewDlpAlertInsight report counts' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'Home' }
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

    It 'returns one report with the original time window and totals for the selected policy' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                ResultData = @([pscustomobject]@{
                    StartTime = '2026-05-23T00:00:00Z'
                    EndTime = '2026-05-30T00:00:00Z'
                    Policies = @(
                        [pscustomobject]@{ PolicyName = 'First'; AlertsGenerated = 3; Rules = @([pscustomobject]@{ RuleName = 'A' }, [pscustomobject]@{ RuleName = 'B' }) }
                        [pscustomobject]@{ PolicyName = 'Second'; AlertsGenerated = 5; Rules = @() }
                    )
                })
            }
        } -ParameterFilter { $Name -eq 'GetDlpAlertAgentPolicyInsight' }

        $reports = @(Get-PurviewDlpAlertInsight -PolicyName 'First')
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetDlpAlertAgentPolicyInsight'
        }
        $reports | Should -HaveCount 1
        $reports[0].StartTime | Should -BeExactly '2026-05-23T00:00:00Z'
        $reports[0].EndTime | Should -BeExactly '2026-05-30T00:00:00Z'
        $reports[0].Policies | Should -HaveCount 1
        $reports[0].Policies[0].PolicyName | Should -BeExactly 'First'
        $reports[0].PolicyCount | Should -Be 1
        $reports[0].RuleCount | Should -Be 2
        $reports[0].TotalAlertsGenerated | Should -Be 3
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

    It 'accepts a terminal singleton report with an unknown service total' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json '{"ResultCode":200,"LastPage":true,"RecordCount":1,"TotalResultCount":-1,"ResultData":{"Policies":[{"AlertsGenerated":9007199254740991,"Rules":[]}]}}'
        } -ParameterFilter { $Name -eq 'GetDlpAlertAgentPolicyInsight' }
        $report = Get-PurviewDlpAlertInsight
        $report.PolicyCount | Should -Be 1
        $report.TotalAlertsGenerated | Should -Be 9007199254740991L
    }

    It 'rejects <Problem> before local filtering or output' -ForEach @(
        @{ Problem = 'multiple reports'; Json = '{"ResultData":[{},{}]}' }
        @{ Problem = 'a null report'; Json = '{"ResultData":[null]}' }
        @{ Problem = 'a continued report'; Json = '{"ResultData":[{"LastPage":false,"Policies":[]}]}' }
        @{ Problem = 'a partial report'; Json = '{"ResultData":[{"ResultCode":206}]}' }
        @{ Problem = 'a populated no-content envelope'; Json = '{"ResultCode":204,"ResultData":[{}]}' }
        @{ Problem = 'a negative record count'; Json = '{"RecordCount":-1,"ResultData":[{}]}' }
        @{ Problem = 'a negative report count'; Json = '{"ResultData":[{"TotalCount":-1}]}' }
        @{ Problem = 'a continued list'; Json = '{"LastPage":false,"ResultData":[{}]}' }
        @{ Problem = 'a mismatched count'; Json = '{"RecordCount":2,"ResultData":[{}]}' }
        @{ Problem = 'a malformed policy list'; Json = '{"ResultData":{"Policies":{}}}' }
        @{ Problem = 'a null policy'; Json = '{"ResultData":{"Policies":[null]}}' }
        @{ Problem = 'a missing count'; BadPolicy = '{}' }
        @{ Problem = 'an unsafe combined total'; BadPolicy = '{"AlertsGenerated":9007199254740988}' }
        @{ Problem = 'a negative count'; BadPolicy = '{"AlertsGenerated":-2}' }
        @{ Problem = 'a Boolean count'; BadPolicy = '{"AlertsGenerated":true}' }
        @{ Problem = 'a fractional count'; BadPolicy = '{"AlertsGenerated":1.5}' }
        @{ Problem = 'a text count'; BadPolicy = '{"AlertsGenerated":"private-fixture"}' }
        @{ Problem = 'a scalar rule list'; BadPolicy = '{"AlertsGenerated":1,"Rules":"private-fixture"}' }
        @{ Problem = 'a malformed rule'; BadPolicy = '{"AlertsGenerated":1,"Rules":[false]}' }
    ) {
        if ($BadPolicy) {
            $Json = '{"ResultData":[{"Policies":[{"PolicyName":"Keep","AlertsGenerated":5},' + $BadPolicy + ']}]}'
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json $Json
        } -ParameterFilter { $Name -eq 'GetDlpAlertAgentPolicyInsight' }
        $items = [Collections.Generic.List[object]]::new()
        { Get-PurviewDlpAlertInsight -PolicyName Keep -ErrorAction Ignore | ForEach-Object { $items.Add($_) } } |
            Should -Throw -ErrorId 'PurviewDlpAlertInsightUnavailable*' -ExpectedMessage 'Purview did not return a usable DLP alert insight report.*'
        $items.Count | Should -Be 0
    }

    It 'distinguishes <Scenario> with Ignore and no caller try block' -ForEach @(
        @{ Scenario = 'a service error message'; Mode = 'ServiceError'; EmptyReport = $false }
        @{ Scenario = 'a numeric failure status with blank ErrorData'; Mode = 'NumericStatus'; EmptyReport = $false }
        @{ Scenario = 'a named HTTP failure status with blank ErrorData'; Mode = 'NamedStatus'; EmptyReport = $false }
        @{ Scenario = 'a thrown helper failure'; Mode = 'HelperThrow'; EmptyReport = $false }
        @{ Scenario = 'an unrelated cancellation exception'; Mode = 'OtherCancellation'; EmptyReport = $false }
        @{ Scenario = 'a nonterminating helper failure'; Mode = 'HelperError'; EmptyReport = $false }
        @{ Scenario = 'an unrelated response object'; Mode = 'InvalidEnvelope'; EmptyReport = $false }
        @{ Scenario = 'a non-object result value'; Mode = 'InvalidResult'; EmptyReport = $false }
        @{ Scenario = 'genuine empty success'; Mode = 'EmptySuccess'; EmptyReport = $true }
        @{ Scenario = 'legacy empty success without a status'; Mode = 'LegacySuccess'; EmptyReport = $true }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest, $Mode)
                $global:alertInsightFixtureContinued = $false
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    param($Mode)
                    $script:alertInsightFixtureMode = $Mode

                    function script:Get-PurviewPageHeader {
                        [CmdletBinding()]
                        param($Page, $TenantId)
                        @{}
                    }

                    function script:Invoke-PurviewRegisteredRoute {
                        [CmdletBinding()]
                        param($Name, $TenantId, $Headers, [switch]$RequireHttp200, [switch]$ValidateJsonMemberNames)
                        if ($Name -ne 'GetDlpAlertAgentPolicyInsight') { throw 'Unexpected fixture route.' }
                        if (-not $RequireHttp200 -or -not $ValidateJsonMemberNames) { throw "Expected strict proxy checks." }
                        $response = [pscustomobject]@{ ResultData = @() }
                        switch ($script:alertInsightFixtureMode) {
                            'ServiceError' {
                                $response | Add-Member NoteProperty ErrorData @{ ErrorMessage = 'synthetic-insight-failure-canary' }
                            }
                            'NumericStatus' {
                                $response | Add-Member NoteProperty ResultCode 403
                                $response | Add-Member NoteProperty ErrorData @{ ErrorMessage = ''; Extra = 'synthetic-insight-failure-canary' }
                            }
                            'NamedStatus' {
                                $response | Add-Member NoteProperty ResultCode 'InternalServerError'
                                $response | Add-Member NoteProperty ErrorData @{ ErrorMessage = '' }
                            }
                            'HelperThrow' {
                                throw 'synthetic-insight-failure-canary'
                            }
                            'OtherCancellation' {
                                throw [OperationCanceledException]::new('synthetic-insight-failure-canary')
                            }
                            'HelperError' {
                                Write-Error 'synthetic-insight-failure-canary'
                            }
                            'InvalidEnvelope' {
                                return [pscustomobject]@{ Unexpected = 'synthetic-insight-failure-canary' }
                            }
                            'InvalidResult' {
                                $response.ResultData = 'synthetic-insight-failure-canary'
                            }
                            'EmptySuccess' {
                                $response | Add-Member NoteProperty ResultCode 200
                            }
                        }
                        return $response
                    }
                } $Mode
                Get-PurviewDlpAlertInsight -ErrorAction Ignore
                $global:alertInsightFixtureContinued = $true
            }).AddArgument($manifest).AddArgument($Mode)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }

            $continued = $runner.Runspace.SessionStateProxy.GetVariable('alertInsightFixtureContinued')
            if ($EmptyReport) {
                $failure | Should -BeNullOrEmpty
                $continued | Should -BeTrue
                $output | Should -HaveCount 1
                $output[0].PolicyCount | Should -Be 0
                $output[0].RuleCount | Should -Be 0
                $output[0].TotalAlertsGenerated | Should -Be 0
                $output[0].Policies | Should -HaveCount 0
            }
            else {
                $output | Should -BeNullOrEmpty
                $continued | Should -BeFalse
                $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewDlpAlertInsightUnavailable*'
                $failure.TargetObject | Should -BeNullOrEmpty
                $failure.Exception.InnerException | Should -BeNullOrEmpty
                (@($failure; $runner.Streams.Error) | Out-String) |
                    Should -Not -Match 'synthetic-insight-failure-canary'
            }
        }
        finally {
            $runner.Dispose()
        }
    }

    It 'preserves the attempted-read error after <Change> under Ignore' -ForEach @(
        @{ Change = 'disconnect'; ErrorId = 'PurviewPortalDisconnected'; ActiveTenant = $null }
        @{ Change = 'replacement'; ErrorId = 'PurviewPortalConnectionChanged'; ActiveTenant = 'synthetic-replacement' }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($Manifest, $Change)
                $global:alertInsightFixtureReads = 0
                $global:alertInsightFixtureReadUsedOriginal = $false
                $global:alertInsightFixtureContinued = $false
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    param($Change)
                    $script:alertInsightFixtureChange = $Change
                    $script:alertInsightFixtureOriginal = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:alertInsightFixtureReplacement = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    foreach ($session in @($script:alertInsightFixtureOriginal, $script:alertInsightFixtureReplacement)) {
                        $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic-session', '/', 'purview.microsoft.com'))
                        $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
                    }

                    function script:Test-PurviewConnectionRefreshRequired { $false }
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers, $MaximumRedirection, $MaximumRetryCount, $SkipHttpErrorCheck)
                        $global:alertInsightFixtureReads++
                        if ($global:alertInsightFixtureReads -ne 1 -or $Method -ne 'GET' -or
                            -not $SkipHttpErrorCheck -or $MaximumRedirection -ne 0 -or $MaximumRetryCount -ne 0 -or $Headers['x-xsrf-token'] -ne 'synthetic-xsrf' -or
                            ([uri]$Uri).AbsolutePath -ne '/apiproxy/di/find/DlpAlertAgentPolicyInsights') {
                            throw 'Unexpected fixture read.'
                        }
                        $global:alertInsightFixtureReadUsedOriginal = [object]::ReferenceEquals($WebSession, $script:alertInsightFixtureOriginal)
                        if ($script:alertInsightFixtureChange -eq 'disconnect') {
                            $null = Disconnect-PurviewPortal
                        }
                        else {
                            $null = Connect-PurviewPortal -WebSession $script:alertInsightFixtureReplacement -TenantId 'synthetic-replacement' -SkipValidation
                        }
                        [pscustomobject]@{
                            StatusCode = 200
                            Headers = @{ 'Content-Type' = 'application/json' }
                            Content = '{"ResultCode":200,"ResultData":[],"Fixture":"synthetic-insight-response-canary"}'
                        }
                    }

                    $null = Connect-PurviewPortal -WebSession $script:alertInsightFixtureOriginal -TenantId 'synthetic-original' -SkipValidation -ErrorAction Stop
                } $Change
                Get-PurviewDlpAlertInsight -ErrorAction Ignore
                $global:alertInsightFixtureContinued = $true
            }).AddArgument($manifest).AddArgument($Change)

            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $failure = $_.Exception.InnerException.ErrorRecord
            }

            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('alertInsightFixtureReads') | Should -Be 1
            $state.GetVariable('alertInsightFixtureReadUsedOriginal') | Should -BeTrue
            $state.GetVariable('alertInsightFixtureContinued') | Should -BeFalse
            $output | Should -BeNullOrEmpty
            ($failure.FullyQualifiedErrorId -split ',', 2)[0] | Should -BeExactly $ErrorId
            $failure.Exception | Should -BeOfType ([OperationCanceledException])
            $failure.Exception.Message | Should -Match 'A request was already attempted\. Check the outcome before retrying\.'
            $failure.TargetObject | Should -BeNullOrEmpty
            (@($failure; $runner.Streams.Error) | Out-String) | Should -Not -Match 'synthetic-insight-response-canary'

            $runner.Commands.Clear()
            $null = $runner.AddScript('(Get-PurviewConnection).TenantId')
            @($runner.Invoke())[0] | Should -Be $ActiveTenant
        }
        finally {
            $runner.Dispose()
        }
    }
}
