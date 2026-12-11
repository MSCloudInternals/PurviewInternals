Describe 'Get-PurviewCopilotDataShareSetting' {
    BeforeEach {
        $module = Get-Module PurviewInternals
        $previousSession = & $module { $script:purviewPortalSession }
        & $module { $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new() }

        Mock Get-PurviewConnection -ModuleName PurviewInternals { [pscustomobject]@{ TenantId = 'synthetic-active-tenant' } }
        Mock Get-PurviewPortalContextHeaders -ModuleName PurviewInternals { @{} }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        $fixture = @{ Content = $null }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ Headers = @{ 'Content-Type' = 'application/json' }; Content = $fixture.Content }
        }
    }

    AfterEach {
        & $module {
            param($Session)
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $Session
        } $previousSession
    }

    It 'uses one bodyless Proxy GET with the active tenant' {
        $fixture.Content = '{"enabled":true}'

        (Get-PurviewCopilotDataShareSetting).enabled | Should -BeTrue

        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Method -eq 'GET' -and
            $Uri.OriginalString -ceq 'https://purview.microsoft.com/apiproxy/medeina/settings/datashare' -and
            $null -eq $Body -and $Headers['x-tid'] -ceq 'synthetic-active-tenant' -and
            $WebSession -is [Microsoft.PowerShell.Commands.WebRequestSession]
        }
    }

    It 'keeps omitted Booleans absent and retains an explicit null' {
        $fixture.Content = '{"allowSubmitFeedback":null}'

        $settings = Get-PurviewCopilotDataShareSetting

        @($settings.PSObject.Properties.Name) | Should -HaveCount 1
        $settings.PSObject.Properties.Name | Should -Be 'allowSubmitFeedback'
        $settings.allowSubmitFeedback | Should -Be $null
    }

    It 'preserves all explicit false values as Booleans' {
        $fixture.Content = '{"allowAuditLogging":false,"allowSubmitFeedback":false,"allowTenantPluginUpload":false,"enabled":false}'

        $settings = Get-PurviewCopilotDataShareSetting -TenantId 'synthetic-tenant'

        foreach ($field in 'allowAuditLogging', 'allowSubmitFeedback', 'allowTenantPluginUpload', 'enabled') {
            $settings.$field | Should -BeOfType ([bool])
            $settings.$field | Should -BeFalse
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Headers['x-tid'] -ceq 'synthetic-tenant' -and $Headers['tenantid'] -ceq 'synthetic-tenant'
        }
    }

    It 'preserves optional lists, maps, and unrecognized fields' {
        $fixture.Content = @'
{
  "allowedRestrictedFeatureFlags": [],
  "complianceRequirements": {},
  "featureFlags": ["synthetic-flag"],
  "freRequirements": {"synthetic": false},
  "mandatoryFeatureFlags": [null],
  "migrationInfo": {"syntheticTimestamp": "2000-01-01T00:00:00Z"},
  "name": "synthetic-settings",
  "partnerWorkspaces": {"synthetic": ["workspace"]},
  "trials": [{"synthetic": true}],
  "futureSetting": {"value": 7}
}
'@

        $settings = Get-PurviewCopilotDataShareSetting

        $settings.allowedRestrictedFeatureFlags | Should -BeNullOrEmpty
        $settings.allowedRestrictedFeatureFlags.GetType() | Should -Be ([object[]])
        $settings.complianceRequirements | Should -BeOfType ([pscustomobject])
        $settings.featureFlags.GetType() | Should -Be ([object[]])
        $settings.featureFlags[0] | Should -Be 'synthetic-flag'
        $settings.freRequirements.synthetic | Should -BeFalse
        $settings.mandatoryFeatureFlags.Count | Should -Be 1
        $settings.mandatoryFeatureFlags[0] | Should -Be $null
        $settings.migrationInfo.syntheticTimestamp | Should -BeOfType ([string])
        $settings.migrationInfo.syntheticTimestamp | Should -BeExactly '2000-01-01T00:00:00Z'
        $settings.name | Should -Be 'synthetic-settings'
        $settings.partnerWorkspaces.synthetic[0] | Should -Be 'workspace'
        $settings.trials[0].synthetic | Should -BeTrue
        $settings.futureSetting.value | Should -Be 7
    }
}
