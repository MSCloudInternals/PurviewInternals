Describe 'Get-PurviewPageHeader' {
    BeforeAll {
        InModuleScope PurviewInternals {
            $script:pageHeaderTestSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:pageHeaderTestSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'test%2Bcookie', '/', 'purview.microsoft.com'))
        }
    }

    AfterAll {
        InModuleScope PurviewInternals {
            $script:pageHeaderTestSession.Dispose()
            Remove-Variable -Name pageHeaderTestSession -Scope Script
        }
    }

    It 'preserves <Page> headers for <Path> with options <Options>' -ForEach @(
        @{ Page = 'AdaptiveScope'; Path = '/settings/adaptivescope'; ClientPage = 'adaptivescope@permission'; Separator = '?' }
        @{ Page = 'AdministrativeUnit'; Path = '/settings/administrativeUnit'; ClientPage = 'administrativeUnit@permission'; Separator = '?' }
        @{ Page = 'Audit'; Path = '/audit/auditsearch'; ClientPage = 'auditsearch@auditlogsearch'; Separator = '?' }
        @{ Page = 'CommunicationCompliance'; Path = '/settings/application-settings/cc'; ClientPage = 'settings_appview@scc-runtime'; Separator = '?' }
        @{ Page = 'ComplianceAlerts'; Path = '/compliancealerts/compliancealerts'; ClientPage = 'compliancealerts@scc'; Separator = '?' }
        @{ Page = 'ContentExplorer'; Path = '/informationprotection/dataclassification/contentexplorer'; ClientPage = 'dataclassificationcontentexplorer@mip'; Separator = '?'; Version = 'session-version' }
        @{ Page = 'DataConnector'; Path = '/settings/dataconnector_allconnectors'; ClientPage = 'dataconnector_allconnectors@datagovernance' }
        @{ Page = 'DataConnectorStatus'; Path = '/settings/dataconnector_myconnectors'; ClientPage = 'dataconnector_myconnectors@datagovernance'; Extra = @{ 'x-servicetype' = 'Ingestion' } }
        @{ Page = 'Device'; Path = '/settings/devices'; ClientPage = 'Devices@wicd-cloud'; Version = '20260515.1' }
        @{ Page = 'DeviceDiagnostics'; Path = '/settings/application-settings/datalossprevention?settingid=DeviceDiagnosticsSettings'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&' }
        @{ Page = 'DeviceHealth'; Path = '/settings/reportdeviceshealth'; ClientPage = 'reportdeviceshealth@mip' }
        @{ Page = 'DevicePackage'; Path = '/settings/deviceonboarding'; ClientPage = 'Onboarding@wicd-cloud'; Version = '20260515.1' }
        @{ Page = 'Dsi'; Path = '/dsi/overviewpage'; ClientPage = 'dsiOverview@dsi'; Separator = '?' }
        @{ Page = 'EndpointDlp'; Path = '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&' }
        @{ Page = 'EntraRole'; Path = '/settings/purviewaadpermissions'; ClientPage = 'purviewaadpermissions@scc'; Separator = '?' }
        @{ Page = 'FileQuarantine'; Path = '/settings/application-settings/datalossprevention?settingid=FileQuarantine'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&' }
        @{ Page = 'Home'; Path = '/home'; ClientPage = 'home@purview-platformexperience'; Separator = '?' }
        @{ Page = 'InformationBarrier'; Path = '/InformationBarrier/Overview'; ClientPage = 'informationbarrieroverviewpurview@mip'; Options = @{ RefererPath = '/InformationBarrier/Overview' } }
        @{ Page = 'InsiderRisk'; Path = '/settings/application-settings/insiderriskmgmt'; ClientPage = 'settings_appview@scc-runtime'; Extra = @{ 'x-aedservice-caller' = 'InsiderRisk'; 'x-client-flights' = 'EnableAPDLPEnforceMode,EnableUseOfEntityForIrmCaseUpdate,EnableCWBSendEmailMigrationForIrm,EnableAdminUnitsForPolicy' } }
        @{ Page = 'JustInTimeProtection'; Path = '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&' }
        @{ Page = 'LicenseUsage'; Path = '/payAsYouGo/cbill/LicenseUsage'; ClientPage = 'licenseUsage@cbill'; Separator = '?' }
        @{ Page = 'Ocr'; Path = '/settings/opticalcharacterrecognition'; ClientPage = 'opticalcharacterrecognition@mip' }
        @{ Page = 'Permissions'; Path = '/settings/purviewpermissions'; ClientPage = 'purviewpermissions@permission'; Separator = '?' }
        @{ Page = 'Audit'; Path = '/audit/auditsearch'; ClientPage = 'auditsearch@auditlogsearch'; Separator = '?'; Options = @{ IncludeAcceptedStatusCode = $true }; Extra = @{ 'x-accepted-statuscode' = '3..|4..|50.' } }
        @{ Page = 'DataConnector'; Path = '/settings/dataconnector_allconnectors'; ClientPage = 'dataconnector_allconnectors@datagovernance'; Options = @{ Ingestion = $true }; Extra = @{ 'x-servicetype' = 'Ingestion' } }
        @{ Page = 'DevicePackage'; Path = '/settings/deviceoffboarding'; ClientPage = 'Offboarding@wicd-cloud'; Version = '20260515.1'; Options = @{ PackageType = 'Offboarding' } }
        @{ Page = 'EndpointDlp'; Path = '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&'; Options = @{ ForAdminCommand = $true }; Extra = @{ 'x-servicetype' = 'Ucc' } }
        @{ Page = 'Home'; Path = '/home'; ClientPage = 'home@purview-platformexperience'; Separator = '?'; Options = @{ IncludeAcceptedStatusCode = $true; Accept = 'text/html' }; Extra = @{ 'x-accepted-statuscode' = '3..|4..|50.'; Accept = 'text/html' } }
        @{ Page = 'JustInTimeProtection'; Path = '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'; ClientPage = 'settings_appview@scc-runtime'; Separator = '&'; Options = @{ ForAdminCommand = $true }; Extra = @{ 'x-servicetype' = 'Ucc' } }
        @{ Page = 'InformationBarrier'; Path = '/informationbarrier/segments'; ClientPage = 'informationbarriersegmentspurview@mip'; Options = @{ RefererPath = '/informationbarrier/segments' } }
        @{ Page = 'InformationBarrier'; Path = '/informationbarrier/policies'; ClientPage = 'informationbarrierpoliciespurview@mip'; Options = @{ RefererPath = '/informationbarrier/policies' } }
        @{ Page = 'InformationBarrier'; Path = '/informationbarrier/applications'; ClientPage = 'informationbarrierapplicationspurview@mip'; Options = @{ RefererPath = '/informationbarrier/applications' } }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Case = $_ } {
            param($Case)

            $session = $script:purviewPortalSession
            $connection = $script:purviewPortalConnection
            try {
                $script:purviewPortalConnection = [pscustomobject]@{
                    TenantId = 'ambient'
                    ClientPackageVersion = 'session-version'
                }
                $options = @{ Page = $Case.Page }
                if ($Case.Page -eq 'ContentExplorer') {
                    Mock Test-PurviewConnectionRefreshRequired { $false }
                    $script:purviewPortalSession = $script:pageHeaderTestSession
                }
                else {
                    $options.WebSession = $script:pageHeaderTestSession
                }
                foreach ($key in $Case.Options.Keys) {
                    $options[$key] = $Case.Options[$key]
                }

                foreach ($withTenant in @($false, $true)) {
                    if ($withTenant) {
                        $options.TenantId = 'tenant +/&'
                    }
                    elseif ($Case.Page -eq 'ContentExplorer') {
                        { Get-PurviewPageHeader @options } | Should -Throw '*TenantId is required*'
                        continue
                    }

                    $expected = @{
                        Accept = 'application/json, text/plain, */*'
                        Referer = "https://purview.microsoft.com$($Case.Path)"
                        'x-clientpage' = $Case.ClientPage
                        'x-clientpkgversion' = if ($Case.Version) { $Case.Version } else { '1.1.722.14' }
                        'x-tabvisible' = 'visible'
                        'request-context' = 'appId=cid-v1:24b64180-172a-4f78-a057-708a336e0df1'
                        'x-xsrf-token' = 'test+cookie'
                    }
                    if ($withTenant) {
                        $expected['x-tid'] = 'tenant +/&'
                        if ($Case.Separator) {
                            $expected.Referer += "$($Case.Separator)tid=tenant%20%2B%2F%26"
                        }
                        if ($Case.Page -eq 'CommunicationCompliance') {
                            $expected['x-anchormailbox'] = 'APP:SupervisionPolicy@tenant +/&'
                        }
                    }
                    foreach ($key in $Case.Extra.Keys) {
                        $expected[$key] = $Case.Extra[$key]
                    }

                    $headers = Get-PurviewPageHeader @options
                    $headers['request-id'] | Should -MatchExactly '^\|[a-f0-9]{32}\.[a-f0-9]{32}$'
                    $headers.Remove('request-id')
                    ($headers.Keys | Sort-Object) | Should -BeExactly ($expected.Keys | Sort-Object)
                    foreach ($key in $expected.Keys) {
                        $headers[$key] | Should -BeExactly $expected[$key] -Because "the $key header must match"
                    }
                }
            }
            finally {
                $script:purviewPortalSession = $session
                $script:purviewPortalConnection = $connection
            }
        }
    }

    It 'rejects <ParameterName> for the <Page> profile' -ForEach @(
        @{ Page = 'Device'; ParameterName = 'PackageType'; Value = 'Offboarding' }
        @{ Page = 'Device'; ParameterName = 'RefererPath'; Value = '/informationbarrier/overview' }
        @{ Page = 'Device'; ParameterName = 'ForAdminCommand'; Value = $true }
        @{ Page = 'Device'; ParameterName = 'Ingestion'; Value = $true }
        @{ Page = 'Device'; ParameterName = 'IncludeAcceptedStatusCode'; Value = $false }
        @{ Page = 'Device'; ParameterName = 'Accept'; Value = 'text/plain' }
        @{ Page = 'ContentExplorer'; ParameterName = 'WebSession' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Case = $_ } {
            param($Case)

            Mock Get-PurviewPortalRequestHeader { throw 'Unexpected header construction.' }
            $options = @{ Page = $Case.Page; TenantId = 'test'; ErrorAction = 'Ignore' }
            $options[$Case.ParameterName] = if ($Case.ParameterName -eq 'WebSession') { $script:pageHeaderTestSession } else { $Case.Value }
            { Get-PurviewPageHeader @options } |
                Should -Throw -ExpectedMessage "Parameter '-$($Case.ParameterName)' is not supported for Purview page '$($Case.Page)'."
            Should -Invoke Get-PurviewPortalRequestHeader -Exactly -Times 0
        }
    }

    It 'adds the active session tenant only to referers that use tid' {
        InModuleScope PurviewInternals {
            Mock Test-PurviewConnectionRefreshRequired { $false }
            $session = $script:purviewPortalSession
            $connection = $script:purviewPortalConnection
            try {
                $script:purviewPortalSession = $script:pageHeaderTestSession
                $script:purviewPortalConnection = [pscustomobject]@{ TenantId = 'ambient' }

                $audit = Get-PurviewPageHeader -Page 'Audit' -ErrorAction Stop -Verbose:$false
                $audit.Referer | Should -BeExactly 'https://purview.microsoft.com/audit/auditsearch?tid=ambient'
                $audit['x-tid'] | Should -BeExactly 'ambient'

                $device = Get-PurviewPageHeader -Page 'Device'
                $device.Referer | Should -BeExactly 'https://purview.microsoft.com/settings/devices'
                $device['x-tid'] | Should -BeExactly 'ambient'
            }
            finally {
                $script:purviewPortalSession = $session
                $script:purviewPortalConnection = $connection
            }
        }
    }

    It 'rejects a zero-width-space page name admitted by ValidateSet' {
        InModuleScope PurviewInternals {
            $pageName = "Aud$([char]0x200B)it"
            { Get-PurviewPageHeader -Page $pageName } |
                Should -Throw -ExpectedMessage "Invalid Purview page '$pageName'."
        }
    }

    It 'rejects unknown pages during parameter binding' {
        InModuleScope PurviewInternals {
            { Get-PurviewPageHeader -Page 'Unknown' } | Should -Throw -ErrorId 'ParameterArgumentValidationError,Get-PurviewPageHeader'
        }
    }
}
