Describe 'Assert-PurviewJsonDocument' {
    It 'requires an object only when requested' {
        InModuleScope PurviewInternals {
            Assert-PurviewJsonDocument -Json '{"items":[]}' -RequireObject
            Assert-PurviewJsonDocument -Json '[{}]'
            { Assert-PurviewJsonDocument -Json '[{}]' -RequireObject } | Should -Throw 'Expected a JSON object.'
        }
    }

    It 'rejects exact duplicates during parsing' {
        InModuleScope PurviewInternals {
            { Assert-PurviewJsonDocument -Json '{"id":1,"id":2}' } | Should -Throw -ErrorId 'JsonException,Assert-PurviewJsonDocument'
        }
    }

    It 'rejects case-insensitive duplicate names inside nested arrays' {
        InModuleScope PurviewInternals {
            { Assert-PurviewJsonDocument -Json '{"items":[{"id":1,"ID":2}]}' } | Should -Throw 'Ambiguous JSON property names.'
        }
    }

    It 'accepts the configured depth and rejects deeper documents' {
        InModuleScope PurviewInternals {
            Assert-PurviewJsonDocument -Json '{"items":[{}]}' -Depth 3
            { Assert-PurviewJsonDocument -Json '{"items":[{}]}' -Depth 2 } | Should -Throw -ErrorId 'JsonReaderException,Assert-PurviewJsonDocument'
        }
    }
}

Describe 'Invoke-PurviewRegisteredRoute' {
    It 'blocks preview routes unless explicitly allowed' {
        InModuleScope PurviewInternals {
            { Invoke-PurviewRegisteredRoute -Name 'GetAppRetentionPolicy' -TenantId '11111111-1111-1111-1111-111111111111' } | Should -Throw '*not marked stable*'
        }
    }

    It 'requires the unstable override for the EDM diagnostics route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest { throw 'Unexpected proxy dispatch' }
            { Invoke-PurviewRegisteredRoute -Name 'GetDlpEdmSchemas' } | Should -Throw '*not marked stable*'
            Should -Invoke Invoke-PurviewProxyRequest -Times 0 -Exactly
        }
    }

    It 'dispatches stable proxy registry routes without requiring the unstable override' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @('ok')
                }
            } -ParameterFilter {
                $Path -eq '/di/find/DlpCompliancePolicy' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                [string]::IsNullOrEmpty($TenantQueryParameterName)
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetDlpCompliancePolicy' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.value | Should -Be @('ok')
        }
    }

    It 'preserves singleton arrays only when requested for <_>' -ForEach @(
        'GetAuditEnabled', 'GetPurviewDeviceOnboardingPackage', 'GetPurviewDeviceOffboardingPackage'
    ) {
        InModuleScope PurviewInternals -Parameters @{ Route = $_ } {
            Mock Invoke-PurviewProxyRequest { return ,@('only') }

            $null = Invoke-PurviewRegisteredRoute -Name $Route -TenantId 'tenant'
            Should -Invoke Invoke-PurviewProxyRequest -Times 1 -Exactly -ParameterFilter { !$PreserveJsonArray }

            $result = Invoke-PurviewRegisteredRoute -Name $Route -TenantId 'tenant' -PreserveJsonArray `
                -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonDateStrings
            Should -Invoke Invoke-PurviewProxyRequest -Times 2 -Exactly
            Should -Invoke Invoke-PurviewProxyRequest -Times 1 -Exactly -ParameterFilter {
                $RequireHttp200 -and $ValidateJsonMemberNames -and $PreserveJsonDateStrings -and $PreserveJsonArray
            }
            ($result -is [array]) | Should -BeTrue
            $result | Should -HaveCount 1
            $result[0] | Should -Be 'only'
        }
    }

    It 'does not infer date handling for <_>' -ForEach 'GetDlpSetting', 'GetCopilotDataShareSettings' {
        InModuleScope PurviewInternals -Parameters @{ Route = $_ } {
            Mock Invoke-PurviewProxyRequest {}
            Invoke-PurviewRegisteredRoute -Name $Route -TenantId 'tenant'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter { !$PreserveJsonDateStrings }
        }
    }

    It 'uses only caller-selected decoding for classification types' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest { return ,@('only') }
            $null = Invoke-PurviewRegisteredRoute -Name GetPurviewClassificationType -TenantId 'tenant'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                !$JsonAsHashtable -and !$PreserveJsonArray -and !$PreserveJsonDateStrings
            }
            $null = Invoke-PurviewRegisteredRoute -Name GetPurviewClassificationType -TenantId 'tenant' -JsonAsHashtable
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                $JsonAsHashtable -and !$PreserveJsonArray -and !$PreserveJsonDateStrings
            }
        }
    }

    It 'passes explicit response options through without depending on a route default' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest { return ,@('only') }
            $result = Invoke-PurviewRegisteredRoute -Name GetAuditLogSearch -PreserveJsonArray -PreserveJsonNames -OpaqueJsonProperty 'externalId'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                $PreserveJsonArray -and $PreserveJsonNames -and $OpaqueJsonProperty -ceq 'externalId'
            }
            ($result -is [array]) | Should -BeTrue
            $result | Should -HaveCount 1
        }
    }

    It 'does not infer native page context from the saved query route name' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewPageRequest { throw 'Unexpected page request' }
            Mock Invoke-PurviewProxyRequest { 'proxy' }
            $values = @{ PageSize = 1; EncodedFilter = 'sample' }
            $result = Invoke-PurviewRegisteredRoute -Name GetMipSavedQueries -AllowUnstable -TenantId 'tenant' -PlaceholderValues $values
            $result | Should -BeExactly 'proxy'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 0
        }
    }

    It 'forwards registry-defined POST bodies to the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    overallScore = [pscustomobject]@{
                        aggregatedScorePercentage = 55.34
                    }
                }
            } -ParameterFilter {
                $Path -eq '/cpm/v1.0/Tenant/CompliancePostureSummary' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Body.summaryType -eq 'OverallScoreWithRegulationAndServiceBreakdown' -and
                $Body.topEntitiesCount -eq 5
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetComplianceManagerPostureSummary'
            $result.overallScore.aggregatedScorePercentage | Should -Be 55.34
        }
    }

    It 'prefers an explicit body override over the registry default body' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    DisplayName = 'Organization Management'
                }
            } -ParameterFilter {
                $Path -eq '/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinition' -and
                $Method -eq 'POST' -and
                $Body.RoleIdentifier.RoleId -eq 'role-group-1'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleGroupDetail' -Body @{
                Version        = '1'
                RoleIdentifier = @{
                    RoleType = 'RBACRoleGroup'
                    Name     = 'OrganizationManagement'
                    RoleId   = 'role-group-1'
                }
            }

            $result.DisplayName | Should -Be 'Organization Management'
        }
    }

    It 'dispatches the AI baseline summary route through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    secureScore = 91
                }
            } -ParameterFilter {
                $Path -eq '/cpm/v1.0/Tenant/AIBaselineSummary' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetAIBaselineSummary'
            $result.secureScore | Should -Be 91
        }
    }

    It 'dispatches the app retention preview route through the proxy surface when explicitly allowed' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ResultCode = 'NoContent'
                    ResultData = $null
                }
            } -ParameterFilter {
                $Path -eq '/di/find/AppRetentionCompliancePolicy' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetAppRetentionPolicy' -TenantId '11111111-1111-1111-1111-111111111111' -AllowUnstable
            $result.ResultCode | Should -Be 'NoContent'
        }
    }

    It 'replaces custom placeholders for stable AI recommendation routes' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Scenario = 'Compliance'
                        }
                    )
                }
            } -ParameterFilter {
                $Path -eq '/di/find/PurviewForAI?tenantid=11111111-1111-1111-1111-111111111111&filter=PurviewAIScenario%20eq%20%27P4AIAdhocQuery14%27&startTime=2026-05-01T00%3A00%3A00.000Z&endTime=2026-06-01T00%3A00%3A00.000Z' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewForAIComplianceRecommendation' -TenantId '11111111-1111-1111-1111-111111111111' -PlaceholderValues @{
                EncodedRecommendationStartTime      = '2026-05-01T00%3A00%3A00.000Z'
                EncodedRecommendationEndTime        = '2026-06-01T00%3A00%3A00.000Z'
                EncodedPurviewForAIComplianceFilter = 'PurviewAIScenario%20eq%20%27P4AIAdhocQuery14%27'
            }

            $result.value | Should -HaveCount 1
        }
    }

    It 'uses the active connection tenant for placeholder substitution when no TenantId is supplied' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection {
                [pscustomobject]@{
                    TenantId = '11111111-1111-1111-1111-111111111111'
                }
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    enabled = $true
                }
            } -ParameterFilter {
                $Path -eq '/di/find/PurviewForAISetting?tenantid=11111111-1111-1111-1111-111111111111' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewForAISetting'
            $result.enabled | Should -BeTrue
        }
    }

    It 'dispatches stable service registry routes through the service surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    name = 'purview-account'
                }
            } -ParameterFilter {
                $Path -eq '/account?api-version=2019-11-01-preview' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                $Resource -eq 'https://api.purview-service.microsoft.com/' -and
                $ServiceType -eq '73c2949e-da2d-457a-9607-fcc665198967'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAccountDetail' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.name | Should -Be 'purview-account'
        }
    }

    It 'dispatches stable Microsoft Entra role routes through the portal surface' {
        InModuleScope PurviewInternals {
            Mock Update-PurviewConnectionSettings {}
            Mock Invoke-PurviewPortalRequest {
                [pscustomobject]@{
                    data = [pscustomobject]@{
                        CurrentPage = @()
                    }
                }
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewEntraRole'
            @($result.data.CurrentPage).Count | Should -Be 0
            Should -Invoke Invoke-PurviewPortalRequest -Times 1 -Exactly -Scope It
        }
    }

    It 'dispatches stable data connector tenant license routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    License = 'E5'
                }
            } -ParameterFilter {
                $Path -eq '/dgs/Item/GetTenantLicense' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorTenantLicense'
            $result.License | Should -Be 'E5'
        }
    }

    It 'dispatches stable data connector status routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    Results = $true
                }
            } -ParameterFilter {
                $Path -eq '/Ingestion/NativeConnectorJob/hasValidLicense' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDataConnectorLicenseStatus'
            $result.Results | Should -BeTrue
        }
    }

    It 'dispatches stable device routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                @(
                    [pscustomobject]@{
                        ComputerDnsName = 'desktop-elp1toi'
                    }
                )
            } -ParameterFilter {
                $Path -eq '/mtp/ndr/dlpmachines' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDevice'
            $result | Should -HaveCount 1
        }
    }

    It 'dispatches stable device health routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    Count = 5
                }
            } -ParameterFilter {
                $Path -eq '/mtp/ndr/dlpmachines/count?lookingBackInDays=30' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceCountLast30Day'
            $result.Count | Should -Be 5
        }
    }

    It 'dispatches stable device package routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=onboarding;05/30/2026 07:24:29;1001'
            } -ParameterFilter {
                $Path -eq '/WdatpPublicApi/dlp/onboard/sasuri?packageType=0&mgmtTool=4' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewDeviceOnboardingPackage'
            $result | Should -Be 'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=onboarding;05/30/2026 07:24:29;1001'
        }
    }

    It 'replaces tenant placeholders in stable Insider Risk routes before proxy dispatch' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = $true
                }
            } -ParameterFilter {
                $Path -eq '/insiderrisk/insiderrisk/api/v1.0/11111111-1111-1111-1111-111111111111/IsMcasEnabled' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskMcasEnabled' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.value | Should -BeTrue
        }
    }

    It 'replaces tenant placeholders in stable Insider Risk scoring routes before proxy dispatch' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    name     = 'GetPurviewInsiderRiskPolicyScoringDefault'
                    surface  = 'Proxy'
                    family   = 'insiderrisk'
                    method   = 'GET'
                    path     = '/insiderrisk/insiderrisk/api/v1.0/{TenantId}/PolicyScoringDefaults'
                    stable   = $true
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskPolicyScoringDefault' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @()
                }
            } -ParameterFilter {
                $Path -eq '/insiderrisk/insiderrisk/api/v1.0/11111111-1111-1111-1111-111111111111/PolicyScoringDefaults' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewInsiderRiskPolicyScoringDefault' -TenantId '11111111-1111-1111-1111-111111111111' -Headers @{}
            @($result.value).Count | Should -Be 0
        }
    }

    It 'dispatches stable OCR routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ResultCode = 'Success'
                }
            } -ParameterFilter {
                $Path -eq '/di/find/OcrConfiguration' -and
                $Method -eq 'GET'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewOcrConfiguration'
            $result.ResultCode | Should -Be 'Success'
        }
    }

    It 'preserves Service arrays only on request' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewServiceRequest { return ,@('only') }
            $null = Invoke-PurviewRegisteredRoute -Name GetPurviewCatalogOverview -TenantId 'tenant'
            Should -Invoke Invoke-PurviewServiceRequest -Exactly -Times 1 -ParameterFilter { !$PreserveJsonArray }

            $result = Invoke-PurviewRegisteredRoute -Name GetPurviewCatalogTypeDefinition -TenantId 'tenant' -PreserveJsonArray
            Should -Invoke Invoke-PurviewServiceRequest -Exactly -Times 1 -ParameterFilter { $PreserveJsonArray }
            ($result -is [array]) | Should -BeTrue
            $result | Should -HaveCount 1
        }
    }

    It 'dispatches stable catalog service routes through the service surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    entityDefs = @()
                }
            } -ParameterFilter {
                $Path -eq '/catalog/api/atlas/v2/types/typedefs?includeTermTemplate=true&api-version=2022-11-03' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                $Resource -eq 'https://api.purview-service.microsoft.com/' -and
                $ServiceType -eq '73c2949e-da2d-457a-9607-fcc665198967'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewCatalogTypeDefinition' -TenantId '11111111-1111-1111-1111-111111111111'
            @($result.entityDefs).Count | Should -Be 0
        }
    }

    It 'dispatches stable Communication Compliance routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name = 'User-reported messages'
                        }
                    )
                }
            } -ParameterFilter {
                $Path -eq '/gws/CommsComplianceService/api/v1/Supervision/Policy?$top=25' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetCommunicationCompliancePolicy' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.value[0].Name | Should -Be 'User-reported messages'
        }
    }

    It 'dispatches live-captured Communication Compliance setting and capability routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @()
                }
            } -ParameterFilter {
                $Path -eq '/gws/CommsComplianceService/api/v1/Supervision/CommunicationTemplate?$top=50' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    SettingType = 'Privacy'
                    Value       = '{"AnonymizeUserName":true}'
                }
            } -ParameterFilter {
                $Path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('Privacy')" -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    SettingType = 'CrossPolicyRemediation'
                    Value       = '{"CPREnabled":true}'
                }
            } -ParameterFilter {
                $Path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('CrossPolicyRemediation')" -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    SettingType = 'PolicyMatchPreservation'
                    Value       = '{"PreservationPeriodInDays":365}'
                }
            } -ParameterFilter {
                $Path -eq "/gws/CommsComplianceService/api/v1/Supervision/Setting('PolicyMatchPreservation')" -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    CBACAlias       = 'CommunicationCompliance'
                    CBACCheckResult = $true
                }
            } -ParameterFilter {
                $Path -eq '/gws/CommsComplianceService/api/v1/Supervision/CBAC/' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Body.CBACAlias -eq 'CommunicationCompliance' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            (Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceNoticeTemplate' -TenantId '11111111-1111-1111-1111-111111111111').value | Should -Be @()
            (Invoke-PurviewRegisteredRoute -Name 'GetCommunicationCompliancePrivacySetting' -TenantId '11111111-1111-1111-1111-111111111111').SettingType | Should -Be 'Privacy'
            (Invoke-PurviewRegisteredRoute -Name 'GetCommunicationComplianceCrossPolicyRemediationSetting' -TenantId '11111111-1111-1111-1111-111111111111').SettingType | Should -Be 'CrossPolicyRemediation'
            (Invoke-PurviewRegisteredRoute -Name 'GetCommunicationCompliancePolicyMatchPreservationSetting' -TenantId '11111111-1111-1111-1111-111111111111').SettingType | Should -Be 'PolicyMatchPreservation'
            (Invoke-PurviewRegisteredRoute -Name 'TestCommunicationComplianceCapability' -TenantId '11111111-1111-1111-1111-111111111111').CBACCheckResult | Should -BeTrue
        }
    }

    It 'dispatches stable eDiscovery routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                @(
                    [pscustomobject]@{
                        displayName = 'Case Management'
                    }
                )
            } -ParameterFilter {
                $Path -eq '/aedmcc/ediscovery/v1/getEDiscoveryRolesMapping' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetEDiscoveryRoleMapping' -TenantId '11111111-1111-1111-1111-111111111111'
            $result[0].displayName | Should -Be 'Case Management'
        }
    }

    It 'dispatches stable Purview permission routes through the proxy surface with their registry body' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                @(
                    [pscustomobject]@{
                        DisplayName = 'Purview Administrators'
                    }
                )
            } -ParameterFilter {
                $Path -eq '/gws/ComplianceAuthServer/v1.0/GetRBACRoleGroupDefinitions' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Body.Version -eq '1'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewRoleGroupDefinition'
            $result[0].DisplayName | Should -Be 'Purview Administrators'
        }
    }

    It 'dispatches stable administrative unit routes through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            displayName = 'APAC'
                        }
                    )
                }
            } -ParameterFilter {
                $Path -eq '/msgraph/v1.0/directory/administrativeUnits' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetPurviewAdministrativeUnit' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.value[0].displayName | Should -Be 'APAC'
        }
    }

    It 'dispatches the stable audit search route through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    totalCount = 0
                }
            } -ParameterFilter {
                $Path -eq '/adtsch/AuditLogSearch?pageSize=150' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.totalCount | Should -Be 0
        }
    }

    It 'uses the requested page size and opaque continuation on the audit proxy route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'Audit' }
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{ pageResult = @(); pageSize = 1 }
            }

            $token = 'Ab+/%2b=='
            $page = Get-PurviewAuditSearchResult -TenantId '11111111-1111-1111-1111-111111111111' -PageSize 1 -ContinuationToken $token

            $page.PageSize | Should -Be 1
            $page.HasMorePages | Should -BeFalse
            Should -Invoke Invoke-PurviewProxyRequest -Times 1 -Exactly -ParameterFilter {
                $Path -ceq '/adtsch/AuditLogSearch?pageSize=1' -and $Method -ceq 'GET' -and
                    $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                    $Headers['x-ms-continuationtoken'] -ceq 'Ab+/%2b=='
            }
        }
    }

    It 'dispatches the stable protection alert route through the proxy surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    RecordCount = 1
                }
            } -ParameterFilter {
                $Path -eq '/di/find/ProtectionAlert' -and
                $Method -eq 'GET' -and
                $TenantId -eq '11111111-1111-1111-1111-111111111111'
            }

            $result = Invoke-PurviewRegisteredRoute -Name 'GetProtectionAlert' -TenantId '11111111-1111-1111-1111-111111111111'
            $result.RecordCount | Should -Be 1
        }
    }
}
