Describe 'PolicyConfig write preflight failures' {
    It 'uses the first record of a valid bare settings array' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                ConvertFrom-Json -InputObject '[{"EndpointDlpGlobalSettingsPsws":[],"WhenChangedUTC":"fixture-first"},{"EndpointDlpGlobalSettingsPsws":[],"WhenChangedUTC":"fixture-second"}]' -NoEnumerate
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -Confirm:$false

            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $Parameters.ConcurrencyToken -ceq 'fixture-first'
            }
        }
    }

    It 'reads and updates alert aggregation from a partial settings record' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ IsUserBaseDlpAlertAggregationEnabled = $false }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            (Get-PurviewDlpAlertAggregationSetting).Enabled | Should -BeFalse
            Set-PurviewDlpAlertAggregationSetting -Enabled $true -Confirm:$false

            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $CmdletName -eq 'Set-PolicyConfig' -and $Parameters.Count -eq 2 -and
                $Parameters.IsUserBaseDlpAlertAggregationEnabled -eq $true -and
                $Parameters.AggregationTimeWindowForDlpAlerts -eq '15'
            }
        }
    }

    It 'does not dispatch a replacement after <Scenario>' -ForEach @(
        @{ Scenario = 'an empty result envelope'; FixtureJson = '{"ResultData":[]}' }
        @{ Scenario = 'an empty value envelope'; FixtureJson = '{"value":[]}' }
        @{ Scenario = 'an explicit service error'; FixtureJson = '{"ErrorData":{"ErrorMessage":"synthetic-private-detail"}}' }
        @{ Scenario = 'an explicit failed status with a record'; FixtureJson = '{"ResultStatus":"Failed","ResultData":[{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Scenario = 'malformed JSON returned as raw text'; FixtureJson = $null }
        @{ Scenario = 'an empty bare object'; FixtureJson = '{}' }
        @{ Scenario = 'an empty selected value record'; FixtureJson = '{"value":[{}]}' }
        @{ Scenario = 'an unrelated selected record'; FixtureJson = '{"ResultData":[{"OtherSetting":true},{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Scenario = 'a failed selected record with settings'; FixtureJson = '{"ResultStatus":"Success","ResultData":[{"ResultStatus":"Failed","EndpointDlpGlobalSettingsPsws":[]},{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Scenario = 'an error on the selected value record'; FixtureJson = '{"value":[{"error":{"message":"synthetic-private-detail"},"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Scenario = 'error data on the selected result record'; FixtureJson = '{"ResultData":[{"ErrorData":{"ErrorMessage":"synthetic-private-detail"},"EndpointDlpGlobalSettingsPsws":[]}]}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ FixtureJson = $FixtureJson } {
            param($FixtureJson)

            Mock Get-PurviewEndpointDlpPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                if ($null -eq $FixtureJson) {
                    return 'broken'
                }
                ConvertFrom-Json -InputObject $FixtureJson -NoEnumerate
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            $failure = {
                Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -Confirm:$false -ErrorAction SilentlyContinue
            } | Should -Throw '*Purview PolicyConfig*' -PassThru

            $failure.Exception.Message | Should -Not -Match 'synthetic-private-detail'
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 0
        }
    }
}
