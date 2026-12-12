Describe 'PolicyConfig write preflight failures' {
    It 'does not dispatch a replacement after <Scenario>' -ForEach @(
        @{ Scenario = 'an empty result envelope'; FixtureJson = '{"ResultData":[]}' }
        @{ Scenario = 'an empty value envelope'; FixtureJson = '{"value":[]}' }
        @{ Scenario = 'an explicit service error'; FixtureJson = '{"ErrorData":{"ErrorMessage":"synthetic-private-detail"}}' }
        @{ Scenario = 'an explicit failed status with a record'; FixtureJson = '{"ResultStatus":"Failed","ResultData":[{"EndpointDlpGlobalSettingsPsws":[]}]}' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ FixtureJson = $FixtureJson } {
            param($FixtureJson)

            Mock Get-PurviewEndpointDlpPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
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
