Describe 'Endpoint DLP read projections' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                ResultData = @([pscustomobject]@{
                    EndpointDlpGlobalSettingsPsws = @(
                        '{"Setting":"CloudAppMode","Value":"Block"}'
                        '{"Setting":"CloudAppRestrictionList","Value":"example.test"}'
                    )
                })
            }
        } -ParameterFilter { $Name -eq 'GetDlpSetting' }
    }

    It 'preserves the full restriction mode with one configured mode' {
        $domain = Get-PurviewEndpointDlpCloudServiceDomain
        $domain.ServiceDomain | Should -BeExactly 'example.test'
        $domain.RestrictionMode | Should -BeExactly 'Block'
    }

    It 'emits no rows when <Command> has no settings' -ForEach @(
        @{ Command = 'Get-PurviewEndpointDlpUnallowedApplication' }
        @{ Command = 'Get-PurviewEndpointDlpUnallowedBrowser' }
    ) {
        @(& $Command) | Should -HaveCount 0
    }
}
