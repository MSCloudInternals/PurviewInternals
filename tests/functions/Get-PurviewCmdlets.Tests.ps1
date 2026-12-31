Describe 'initial Purview cmdlets' {
    BeforeEach {
        InModuleScope PurviewInternals {
            function ConvertTo-TestJwt {
                param(
                    [Parameter(Mandatory)]
                    [hashtable]$Payload
                )

                function ConvertTo-Base64Url {
                    param(
                        [Parameter(Mandatory)]
                        [string]$Json
                    )

                    return [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Json)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
                }

                $header = ConvertTo-Base64Url -Json (@{ alg = 'none' } | ConvertTo-Json -Compress)
                $payloadSegment = ConvertTo-Base64Url -Json ($Payload | ConvertTo-Json -Compress)
                return "$header.$payloadSegment."
            }

            $script:testToken = ConvertTo-TestJwt -Payload @{
                tid                = '11111111-1111-1111-1111-111111111111'
                aud                = 'https://graph.microsoft.com/'
                preferred_username = 'admin@contoso.com'
                exp                = 4102444800
            }
        }
    }

    It 'returns token metadata from the Purview token broker helper' {
        InModuleScope PurviewInternals {
            $script:purviewAccessTokenCache = @{}

            Mock Invoke-PurviewPortalRequest {
                [pscustomobject]@{
                    Token    = $script:testToken
                    NotAfter = 3600
                }
            } -ParameterFilter { $Path -like '/api/Auth/getToken*' }

            $result = Get-PurviewAccessToken -Resource 'https://graph.microsoft.com/'
            $result.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
            $result.Username | Should -Be 'admin@contoso.com'
        }
    }

    It 'reuses cached token metadata for the same broker cookie, resource and service type' {
        InModuleScope PurviewInternals {
            $script:purviewAccessTokenCache = @{}
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession.Cookies.Add([System.Net.Cookie]::new('sccauth', 'fixture-broker-cookie', '/api/Auth', 'purview.microsoft.com'))
            $script:tokenCallCount = 0

            Mock Invoke-PurviewPortalRequest {
                $script:tokenCallCount++
                [pscustomobject]@{
                    Token    = $script:testToken
                    NotAfter = 3600
                }
            } -ParameterFilter { $Path -like '/api/Auth/getToken*' }

            $first = Get-PurviewAccessToken -Resource 'https://api.purview-service.microsoft.com/' -ServiceType '73c2949e-da2d-457a-9607-fcc665198967'
            $second = Get-PurviewAccessToken -Resource 'https://api.purview-service.microsoft.com/' -ServiceType '73c2949e-da2d-457a-9607-fcc665198967'

            $first.AccessToken | Should -Be $second.AccessToken
            $script:tokenCallCount | Should -Be 1
            $first.PSObject.Properties.Name -join ',' | Should -BeExactly 'Resource,ServiceType,AccessToken,NotAfter,TenantId,Audience,Username,ExpiresOnUtc'
            $second.PSObject.Properties.Name -join ',' | Should -BeExactly 'Resource,ServiceType,AccessToken,NotAfter,TenantId,Audience,Username,ExpiresOnUtc'
            $null = Disconnect-PurviewPortal
        }
    }

    It 'returns a combined Purview account object from the service-backed account routes' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    name       = 'purview-account'
                    location   = 'eastus'
                    type       = 'Microsoft.Purview/accounts'
                    sku        = [pscustomobject]@{
                        name = 'Free'
                    }
                    properties = [pscustomobject]@{
                        friendlyName        = 'Contoso Purview'
                        provisioningState   = 'Succeeded'
                        publicNetworkAccess = 'Enabled'
                        createdAt           = '2024-01-01T00:00:00Z'
                    }
                    systemData = [pscustomobject]@{
                        createdAt = '2024-01-01T00:00:00Z'
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewAccountDetail' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    provisionedAccountType       = 'Enterprise'
                    isEligibleForUpgrade         = $true
                    isEligibleForReconcile       = $false
                    isEligibleForManualReconcile = $false
                    isEligibleForAutoReconcile   = $true
                    isEligibleForFreeTier        = $false
                    isEligibleForAzureAccountCreation = $false
                    tenantProperties             = [pscustomobject]@{
                        displayName = 'Contoso'
                    }
                    provisionedAccountProperties = [pscustomobject]@{
                        accountLocation = 'eastus'
                        servicePlans    = @('M365', 'Purview')
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewAccountProvisioningStatus' }

            $result = Get-PurviewAccount
            $result.FriendlyName | Should -Be 'Contoso Purview'
            $result.ProvisionedAccountType | Should -Be 'Enterprise'
            $result.ServicePlans | Should -Be @('M365', 'Purview')
            $result.Raw.Account.name | Should -Be 'purview-account'
        }
    }

    It 'returns feature status records from the service-backed feature route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path        = '/account/features?api-version=2019-11-01-preview'
                    contentType = 'application/json'
                    body        = [pscustomobject]@{
                        features = @('PowerBIReportsEnabled', 'CustomerManagedKeyEnabled')
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewAccountFeature' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    features = [pscustomobject]@{
                        PowerBIReportsEnabled       = $true
                        CustomerManagedKeyEnabled  = $false
                    }
                }
            } -ParameterFilter {
                $Path -eq '/account/features?api-version=2019-11-01-preview' -and
                $Method -eq 'Post' -and
                $ContentType -eq 'application/json' -and
                $Body.features.Count -eq 2
            }

            $result = Get-PurviewAccountFeature
            ($result | Where-Object Name -eq 'PowerBIReportsEnabled').Enabled | Should -BeTrue
            ($result | Where-Object Name -eq 'CustomerManagedKeyEnabled').Enabled | Should -BeFalse
        }
    }

    It 'returns permission records from the service-backed permission route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path        = '/api/gateway/actions/collections/me'
                    contentType = 'application/json'
                    body        = @(
                        'Microsoft.Purview/accounts/read',
                        'Microsoft.Purview/accounts/write'
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewAccountPermission' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    'Microsoft.Purview/accounts/read' = [pscustomobject]@{
                        type          = 'Allowed'
                        containerType = 'Tenant'
                    }
                }
            } -ParameterFilter {
                $Path -eq '/api/gateway/actions/collections/me' -and
                $Method -eq 'Post' -and
                $Headers['x-clientpage'] -eq '/settings/account' -and
                $Body.Count -eq 2
            }

            $result = Get-PurviewAccountPermission
            ($result | Where-Object Action -eq 'Microsoft.Purview/accounts/read').Allowed | Should -BeTrue
            ($result | Where-Object Action -eq 'Microsoft.Purview/accounts/write').Allowed | Should -BeFalse
        }
    }

    It 'returns cached role membership for a named role' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewPortalRequest {
                [pscustomobject]@{
                    rolesChanged = $false
                    cachedRoles  = [pscustomobject]@{
                        PurviewAdmin = $true
                    }
                }
            } -ParameterFilter { $Path -like '/api/v2/auth/GetCachedRoles*' }

            $result = Get-PurviewCachedRole -Name 'PurviewAdmin'
            $result.Present | Should -BeTrue
        }
    }

    It 'returns the proxy audit bootstrap state' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'auditsearch@auditlogsearch'
                }
            } -ParameterFilter { $Page -eq 'Audit' }

            Mock Invoke-PurviewRegisteredRoute { $true } -ParameterFilter {
                $Name -eq 'GetAuditEnabled' -and
                $Headers['x-clientpage'] -eq 'auditsearch@auditlogsearch'
            }
            Get-PurviewAuditStatus | Should -BeTrue
        }
    }

    It 'returns the audit search result envelope from the stable registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'auditsearch@auditlogsearch'
                }
            } -ParameterFilter { $Page -eq 'Audit' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    pageResult = @(
                        [pscustomobject]@{
                            Id = 'audit-1'
                        }
                    )
                    continuationToken = $null
                    pageNumber = 0
                    totalPages = 1
                    pageSize = 150
                    currentPageResultCount = 1
                    resultIndexOffset = 0
                    totalCount = 1
                    auditSearchRequestMetadata = $null
                }
            } -ParameterFilter { $Name -eq 'GetAuditLogSearch' }

            $result = Get-PurviewAuditSearchResult
            $result.RecordCount | Should -Be 1
            $result.TotalCount | Should -Be 1
            $result.Records[0].Id | Should -Be 'audit-1'
        }
    }

    It 'returns a combined audit overview object' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAdminAuditLogConfig {
                [pscustomobject]@{
                    UnifiedAuditLogIngestionEnabled = $true
                    UnifiedAuditLogFirstOptInDate = '2023-02-08T05:41:03.181563Z'
                }
            }

            Mock Get-PurviewAuditStatus { $true }

            Mock Get-PurviewAuditSearchResult {
                [pscustomobject]@{
                    TotalCount = 2
                    CurrentPageResultCount = 2
                    PageSize = 150
                    HasMorePages = $false
                }
            }

            $result = Get-PurviewAuditOverview
            $result.AuditEnabled | Should -BeTrue
            $result.UnifiedAuditLogEnabled | Should -BeTrue
            $result.SearchTotalCount | Should -Be 2
            $result.SearchPageSize | Should -Be 150
            $result.SearchSummary.TotalCount | Should -Be 2
        }
    }

    It 'returns an audit search summary with unique counts and time bounds' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAuditSearchResult {
                [pscustomobject]@{
                    RecordCount = 3
                    TotalCount = 25
                    PageNumber = 0
                    TotalPages = 1
                    PageSize = 150
                    CurrentPageResultCount = 3
                    ResultIndexOffset = 0
                    HasMorePages = $false
                    ContinuationToken = $null
                    AuditSearchRequestMetadata = [pscustomobject]@{
                        SessionId = 'audit-session'
                    }
                    Records = @(
                        [pscustomobject]@{
                            CreationTime = '2026-05-29T10:00:00Z'
                            Operation = 'FileAccessed'
                            Workload = 'SharePoint'
                            UserId = 'alex@contoso.com'
                        },
                        [pscustomobject]@{
                            CreationTime = '2026-05-30T11:00:00Z'
                            Operation = 'FileAccessed'
                            Workload = 'Exchange'
                            UserId = 'alex@contoso.com'
                        },
                        [pscustomobject]@{
                            CreationTime = '2026-05-31T12:00:00Z'
                            Operation = 'FileDeleted'
                            Workload = 'SharePoint'
                            UserId = 'jamie@contoso.com'
                        }
                    )
                }
            }

            $result = Get-PurviewAuditSearchSummary
            $result.TotalCount | Should -Be 25
            $result.UniqueOperationCount | Should -Be 2
            $result.UniqueWorkloadCount | Should -Be 2
            $result.UniqueUserCount | Should -Be 2
            $result.EarliestCreationTime | Should -Be ([datetime]'2026-05-29T10:00:00Z')
            $result.LatestCreationTime | Should -Be ([datetime]'2026-05-31T12:00:00Z')
        }
    }

    It 'returns audit event aggregates grouped by the requested dimension' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAuditSearchResult {
                [pscustomobject]@{
                    RecordCount = 4
                    Records = @(
                        [pscustomobject]@{
                            Operation = 'FileAccessed'
                            Workload = 'SharePoint'
                            UserId = 'alex@contoso.com'
                        },
                        [pscustomobject]@{
                            Operation = 'FileAccessed'
                            Workload = 'SharePoint'
                            UserId = 'jamie@contoso.com'
                        },
                        [pscustomobject]@{
                            Operation = 'FileDeleted'
                            Workload = 'Exchange'
                            UserId = 'alex@contoso.com'
                        },
                        [pscustomobject]@{
                            Operation = 'FileAccessed'
                            Workload = 'Exchange'
                            UserId = 'alex@contoso.com'
                        }
                    )
                }
            }

            $result = Get-PurviewAuditEventAggregate -By Operation -Top 1
            $result | Should -HaveCount 1
            $result[0].Value | Should -Be 'FileAccessed'
            $result[0].Count | Should -Be 3
            $result[0].Percentage | Should -Be 75
        }
    }

    It 'reads only an unambiguous top-level rule ID from alert policy scenario <Case>' -ForEach @(
        @{ Case = 'whitespace'; Json = '{ "DlpRuleId" : "ID" }'; Valid = $true }
        @{ Case = 'escaped key'; Json = '{"DlpRule\u0049d":"ID"}'; Valid = $true }
        @{ Case = 'case variant'; Json = '{"dlpruleid":"ID"}'; Valid = $true }
        @{ Case = 'unrelated'; Json = '{"kind":"other"}' }
        @{ Case = 'empty'; Json = '{}' }
        @{ Case = 'nested only'; Json = '{"other":{"DlpRuleId":"ID"}}' }
        @{ Case = 'array'; Json = '[{"DlpRuleId":"ID"}]' }
        @{ Case = 'duplicate'; Json = '{"DlpRuleId":"ID","DlpRuleId":"ID"}' }
        @{ Case = 'case collision'; Json = '{"DlpRuleId":"ID","dlpruleid":"ID"}' }
        @{ Case = 'incomplete'; Json = '{"DlpRuleId":"ID"' }
        @{ Case = 'invalid'; Json = '{"DlpRuleId":"not-an-id"}' }
        @{ Case = 'unassigned'; Json = '{"DlpRuleId":"00000000-0000-0000-0000-000000000000"}' }
        @{ Case = 'private duplicate'; Json = '{"priv-alert":1,"priv-alert":2,"DlpRuleId":"ID"}' }
    ) {
        $id = '4976af21-0718-47c3-80e8-757a5bd21d9d'
        $scenario = $Json.Replace('ID', $id)
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ResultData = @([pscustomobject]@{ Name = 'Example'; ExternalScenarioData = $scenario }) }
        }
        $result = @(Get-PurviewAlertPolicy -ErrorVariable scenarioErrors)
        $scenarioErrors | Should -BeNullOrEmpty
        $result.Count | Should -Be 1
        $result[0].Raw.ExternalScenarioData | Should -BeExactly $scenario
        if ($Valid) { $result[0].DlpRuleId | Should -BeExactly $id }
        else { $null -eq $result[0].DlpRuleId | Should -BeTrue }
        ($global:Error | Out-String) | Should -Not -Match 'priv-alert'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly
    }

    It 'preserves full error history for malformed alert policy scenario data' {
        . "$PSScriptRoot/../assets/ErrorHistory.ps1"
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ResultData = @([pscustomobject]@{ Name = 'Example'; ExternalScenarioData = '{"priv-alert":1,"priv-alert":2}' }) }
        }
        $originalErrors = $global:Error.ToArray()
        try {
            $previousErrors = Initialize-FullErrorHistory
            $null = Get-PurviewAlertPolicy
            Assert-ErrorHistory -Expected $previousErrors
        }
        finally {
            $global:Error.Clear()
            $global:Error.AddRange($originalErrors)
        }
    }

    It 'returns compliance alert policies through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute { throw 'Unexpected alert policy request.' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name = 'DLP-Endpoint DLP - Patriot High'
                            Policy = 'Endpoint DLP'
                            Workload = 'Endpoint'
                            Severity = 'High'
                            Disabled = $false
                            Mode = 'Enforce'
                            Priority = 0
                            IsSystemRule = $false
                            NotificationEnabled = $false
                            NotifyUser = @('TenantAdmins')
                            Operation = @('DlpRuleGenerateAlertMatch')
                            ExternalScenarioData = '{"DlpRuleId":"4976af21-0718-47c3-80e8-757a5bd21d9d"}'
                            CreatedBy = 'admin@contoso.com'
                            LastModifiedBy = 'admin@contoso.com'
                            WhenCreatedUTC = '2026-05-01T00:00:00Z'
                            WhenChangedUTC = '2026-05-02T00:00:00Z'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetProtectionAlert' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'compliancealerts@scc'
                }
            } -ParameterFilter { $Page -eq 'ComplianceAlerts' }

            $result = Get-PurviewAlertPolicy -EnabledOnly
            Should -Invoke Invoke-PurviewRegisteredRoute -Exactly -Times 1 -ParameterFilter { $Name -eq 'GetProtectionAlert' }
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'DLP-Endpoint DLP - Patriot High'
            $result[0].Policy | Should -Be 'Endpoint DLP'
            $result[0].Severity | Should -Be 'High'
            $result[0].Operations | Should -Contain 'DlpRuleGenerateAlertMatch'
            $result[0].Enabled | Should -BeTrue
            $result[0].DlpRuleId | Should -Be '4976af21-0718-47c3-80e8-757a5bd21d9d'
        }
    }

    It 'returns catalog type definitions through the stable service-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    enumDefs = @(
                        [pscustomobject]@{
                            category = 'ENUM'
                            name = 'classification_status'
                            description = 'Enum definition'
                            typeVersion = '1.0'
                            elementDefs = @('Draft', 'Published')
                        }
                    )
                    structDefs = @()
                    classificationDefs = @()
                    entityDefs = @(
                        [pscustomobject]@{
                            category = 'ENTITY'
                            name = 'azure_storage_account'
                            description = 'Storage account entity'
                            typeVersion = '1.0'
                            serviceType = 'AzureStorage'
                            superTypes = @('DataSet')
                            subTypes = @('azure_storage_blob')
                            attributeDefs = @('name', 'qualifiedName')
                            relationshipAttributeDefs = @('columns')
                            businessAttributeDefs = @('owner')
                        }
                    )
                    relationshipDefs = @()
                    termTemplateDefs = @()
                    businessMetadataDefs = @()
                    policyAttributeDefs = @()
                }
            } -ParameterFilter { $Name -eq 'GetPurviewCatalogTypeDefinition' }

            $result = Get-PurviewCatalogTypeDefinition -TypeCategory Entity -Name 'azure_*'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'azure_storage_account'
            $result[0].TypeCategory | Should -Be 'Entity'
            $result[0].AttributeCount | Should -Be 2
            $result[0].RelationshipAttributeCount | Should -Be 1
            $result[0].BusinessAttributeCount | Should -Be 1
            $result[0].ServiceType | Should -Be 'AzureStorage'
        }
    }

    It 'returns a catalog search envelope through the stable service-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path = '/catalog/api/search/query?api-version=2023-02-01-preview&includeTermHierarchy=false'
                    contentType = 'application/json'
                    body = [pscustomobject]@{
                        filter = [pscustomobject]@{
                            and = @(
                                [pscustomobject]@{
                                    not = [pscustomobject]@{
                                        glossaryType = 'AtlasGlossary'
                                    }
                                }
                            )
                        }
                        facets = @(
                            [pscustomobject]@{
                                facet = 'assetType'
                                count = 0
                            }
                        )
                        enableRankingFunction = $false
                    }
                }
            } -ParameterFilter { $Name -eq 'SearchPurviewCatalog' }

            Mock Invoke-PurviewServiceRequest {
                [pscustomobject]@{
                    '@search.count' = 2
                    '@search.count.approximate' = $true
                    '@search.facets' = [pscustomobject]@{
                        assetType = @(
                            [pscustomobject]@{
                                value = 'Azure Blob Storage'
                            }
                        )
                    }
                    value = @(
                        [pscustomobject]@{
                            name = 'asset-one'
                        },
                        [pscustomobject]@{
                            name = 'asset-two'
                        }
                    )
                    continuousToken = 'next-page'
                }
            } -ParameterFilter {
                $Path -eq '/catalog/api/search/query?api-version=2023-02-01-preview&includeTermHierarchy=false' -and
                $Method -eq 'Post' -and
                $ContentType -eq 'application/json' -and
                $Body.keywords -eq 'azure' -and
                $Body.limit -eq 25 -and
                $Body.offset -eq 0
            }

            $result = Search-PurviewCatalog -Keyword 'azure'
            $result.Keyword | Should -Be 'azure'
            $result.TotalCount | Should -Be 2
            $result.CountApproximate | Should -BeTrue
            $result.ReturnedCount | Should -Be 2
            $result.ContinuationToken | Should -Be 'next-page'
            $result.Results.name | Should -Be @('asset-one', 'asset-two')
        }
    }

    It 'returns DLP compliance policy data through the stable registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            name = 'PolicyA'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpCompliancePolicy' -and $TenantId -eq '11111111-1111-1111-1111-111111111111' }

            $result = Get-PurviewDlpCompliancePolicy -TenantId '11111111-1111-1111-1111-111111111111'
            $result.name | Should -Be 'PolicyA'
        }
    }

    It 'selects the DLP policy summary route when requested' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            summary = $true
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpCompliancePolicySummary' }

            $result = Get-PurviewDlpCompliancePolicy -Summary
            $result.summary | Should -BeTrue
        }
    }

    It 'returns DLP sensitive information type data through the stable registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            name = 'SensitiveTypeA'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSensitiveInformationType' }

            $result = Get-PurviewDlpSensitiveInformationType
            $result.name | Should -Be 'SensitiveTypeA'
        }
    }

    It 'returns DLP compliance rule data through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            displayName = 'RuleA'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpComplianceRule' }

            $result = Get-PurviewDlpComplianceRule
            $result.displayName | Should -Be 'RuleA'
        }
    }

    It 'returns a combined Compliance Manager overview object' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    userInfo = [pscustomobject]@{
                        id = 'user-1'
                    }
                    tenantInfo = [pscustomobject]@{
                        license = 'E5'
                    }
                    flights = @('UseOptimizedPostureSummary')
                    scopedAuthorizationRights = @{
                        '/ComplianceManager/Customer' = @('Read')
                    }
                    hasComplianceManagerAdministrationRights = $true
                }
            } -ParameterFilter { $Name -eq 'GetComplianceManagerApplicationUserContext' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    overallScore = [pscustomobject]@{
                        aggregatedScorePercentage = 55.34
                    }
                    serviceSummary = @(
                        [pscustomobject]@{
                            title = 'Microsoft 365'
                        }
                    )
                    regulationSummary = @(
                        [pscustomobject]@{
                            title = 'AI Baseline'
                        }
                    )
                    aggregatedScorePerActionTypeMap = @{
                        CustomerManagedAction = [pscustomobject]@{
                            aggregatedScorePercentage = 14.72
                        }
                    }
                }
            } -ParameterFilter { $Name -eq 'GetComplianceManagerPostureSummary' }

            $result = Get-PurviewComplianceManagerOverview
            $result.TenantInfo.license | Should -Be 'E5'
            $result.OverallScore.aggregatedScorePercentage | Should -Be 55.34
            $result.ServiceSummary[0].title | Should -Be 'Microsoft 365'
        }
    }

    It 'withholds the overview when <Change> changes on read <Read>' -ForEach @(
        @{ Change = 'revision'; Read = 1 }
        @{ Change = 'tenant'; Read = 2 }
        @{ Change = 'revision'; Read = 3 }
        @{ Change = 'disconnect epoch'; Read = 3 }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Change = $Change; Read = $Read } {
            param($Change, $Read)
            $savedEpoch = $script:purviewDisconnectEpoch
            $savedRevision = $script:purviewConnectionRevision
            $state = @{ Count = 0; Tenant = 'initial' }
            Mock Resolve-PurviewSessionTenantId { $state.Tenant }
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                $state.Count++
                if ($state.Count -eq $Read) {
                    if ($Change -eq 'tenant') { $state.Tenant = 'changed' }
                    elseif ($Change -eq 'disconnect epoch') { $script:purviewDisconnectEpoch = [object]::new() }
                    else { $script:purviewConnectionRevision = [object]::new() }
                }
                [pscustomobject]@{ Clouds = @(); Records = @(); SnapshotTimeStamps = @() }
            }
            try {
                $seen = [Collections.Generic.List[object]]::new()
                $expected = if ($Change -eq 'disconnect epoch') { 'PurviewPortalDisconnected*' } else { 'PurviewPortalConnectionChanged*' }
                $options = if ($Change -eq 'tenant') { @{ TenantId = 'override' } } else { @{} }
                { Get-PurviewDataSecurityOverview @options | ForEach-Object { $seen.Add($_) } } |
                    Should -Throw -ErrorId $expected
                $seen.Count | Should -Be 0
                $state.Count | Should -Be $Read
                if ($Change -eq 'tenant') {
                    Should -Invoke Invoke-PurviewRegisteredRoute -Exactly -Times $Read -ParameterFilter { $TenantId -eq 'override' }
                    Should -Invoke Get-PurviewPageHeader -Exactly -Times $Read -ParameterFilter { $TenantId -eq 'override' }
                }
            }
            finally {
                $script:purviewDisconnectEpoch = $savedEpoch
                $script:purviewConnectionRevision = $savedRevision
            }
        }
    }

    It 'returns a combined data security overview object' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-xsrf-token' = 'token' } } -ParameterFilter { $Page -eq 'Home' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    Clouds = @(
                        [pscustomobject]@{
                            CloudName             = 'M365'
                            NotProtectedItemCount = 13
                        }
                    )
                    DeltaClouds = @()
                }
            } -ParameterFilter { $Name -eq 'GetOverallProtectionStatus' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    Records = @(
                        [pscustomobject]@{
                            Name  = 'Fully'
                            Count = 4
                        }
                    )
                    SnapshotTimeStamps = @(
                        [pscustomobject]@{
                            CloudName = 'M365'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetHomeScanStatusAggregate' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    Records = @(
                        [pscustomobject]@{
                            Name  = 'OneDrive'
                            Count = 305
                        },
                        [pscustomobject]@{
                            Name  = 'SharePoint Online'
                            Count = 112
                        }
                    )
                    SnapshotTimeStamps = @(
                        [pscustomobject]@{
                            CloudName = 'M365'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetHomeSensitiveInformationTypeWorkloadAggregate' }

            $result = Get-PurviewDataSecurityOverview
            $result.TotalNotProtectedItemCount | Should -Be 13
            $result.FullyScannedWorkloads[0].Count | Should -Be 4
            $result.TopSensitiveInformationWorkloads[0].Name | Should -Be 'OneDrive'
            $result.Raw.OverallProtectionStatus.Clouds[0].CloudName | Should -Be 'M365'
        }
    }

    It 'returns Compliance Manager automation data through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    tenantAutomationSettings = [pscustomobject]@{
                        secureScoreSettings = [pscustomobject]@{
                            IntegrationLevel = 'All'
                        }
                    }
                    automationEligibleActions = @(
                        [pscustomobject]@{
                            title = 'Enable monitoring for internal communications'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetComplianceManagerAutomationData' }

            $result = Get-PurviewComplianceManagerAutomation
            $result.tenantAutomationSettings.secureScoreSettings.IntegrationLevel | Should -Be 'All'
            $result.automationEligibleActions[0].title | Should -Be 'Enable monitoring for internal communications'
        }
    }

    It 'returns Insider Risk policies through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name = 'Insider Policy A'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetInsiderRiskPolicy' }

            $result = Get-PurviewInsiderRiskPolicy
            $result.Name | Should -Be 'Insider Policy A'
        }
    }

    It 'returns a combined Insider Risk settings object from the live-backed settings routes' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewInsiderRiskTenantStatus {
                [pscustomobject]@{
                    TenantId                  = '11111111-1111-1111-1111-111111111111'
                    IsComplianceOnboarded     = $true
                    IsMdatpOnboarded          = $true
                    IsComplianceAlertsSharing = $true
                    SupportedMachineCount     = 14
                    TotalMachineCount         = 125
                    Raw                       = [pscustomobject]@{
                        source = 'tenant-status'
                    }
                }
            }

            Mock Get-PurviewInsiderRiskCloudAppStatus {
                [pscustomobject]@{
                    IsMcasEnabled = $true
                    Raw           = [pscustomobject]@{
                        source = 'cloud-app-status'
                    }
                }
            }

            Mock Get-PurviewInsiderRiskIndicatorLimit {
                [pscustomobject]@{
                    VariantOverallLimit      = 100
                    VariantPerIndicatorLimit = 10
                    Raw                      = [pscustomobject]@{
                        source = 'indicator-limit'
                    }
                }
            }

            Mock Get-PurviewInsiderRiskCustomIndicator { @() }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{ Name = 'Insider Policy A' },
                        [pscustomobject]@{ Name = 'Insider Policy B' }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetInsiderRiskPolicy' }

            $result = Get-PurviewInsiderRiskSetting -TenantId '11111111-1111-1111-1111-111111111111'
            $result.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
            $result.PolicyCount | Should -Be 2
            $result.CustomIndicatorCount | Should -Be 0
            $result.IsComplianceOnboarded | Should -BeTrue
            $result.IsMcasEnabled | Should -BeTrue
            $result.SupportedMachineCount | Should -Be 14
            $result.IndicatorVariantOverallLimit | Should -Be 100
            $result.IndicatorVariantPerLimit | Should -Be 10
            $result.ScoringDefaultCount | Should -Be $null
        }
    }

    It 'returns Insider Risk scoring defaults when requested in detailed mode' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewInsiderRiskTenantStatus {
                [pscustomobject]@{
                    TenantId                  = '11111111-1111-1111-1111-111111111111'
                    IsComplianceOnboarded     = $true
                    IsMdatpOnboarded          = $true
                    IsComplianceAlertsSharing = $true
                    SupportedMachineCount     = 14
                    TotalMachineCount         = 125
                    Raw                       = [pscustomobject]@{}
                }
            }
            Mock Get-PurviewInsiderRiskCloudAppStatus { [pscustomobject]@{ IsMcasEnabled = $true; Raw = [pscustomobject]@{} } }
            Mock Get-PurviewInsiderRiskIndicatorLimit { [pscustomobject]@{ VariantOverallLimit = 100; VariantPerIndicatorLimit = 10; Raw = [pscustomobject]@{} } }
            Mock Get-PurviewInsiderRiskCustomIndicator { @() }
            Mock Get-PurviewInsiderRiskPolicyScoringDefault {
                @(
                    [pscustomobject]@{
                        Scenario                       = 'DepartingEmployeeSPV'
                        TriggerGroupingCategoryCount   = 2
                        IndicatorGroupingCategoryCount = 4
                        Raw                            = [pscustomobject]@{
                            scenario = 'DepartingEmployeeSPV'
                        }
                    }
                )
            }
            Mock Get-PurviewInsiderRiskPolicy { }

            $result = Get-PurviewInsiderRiskSetting -Detailed -TenantId '11111111-1111-1111-1111-111111111111'
            $result.ScoringDefaultCount | Should -Be 1
            $result.ScoringDefaults | Should -HaveCount 1
            $result.ScoringDefaults[0].Scenario | Should -Be 'DepartingEmployeeSPV'
            $result.ScoringDefaults[0].IndicatorGroupingCategoryCount | Should -Be 4
        }
    }

    It 'returns Insider Risk tenant status through the live-backed settings route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'InsiderRisk' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    isComplianceOnboarded   = $true
                    isMdatpOnboarded        = $true
                    complianceAlertsSharing = $true
                    supportedMachinesCount  = 14
                    totalMachinesCount      = 125
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskTenantStatus' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewInsiderRiskTenantStatus
            $result.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
            $result.IsComplianceOnboarded | Should -BeTrue
            $result.IsMdatpOnboarded | Should -BeTrue
            $result.TotalMachineCount | Should -Be 125
        }
    }

    It 'returns Insider Risk cloud app status through the live-backed settings route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'InsiderRisk' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = $true } } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskMcasEnabled' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewInsiderRiskCloudAppStatus
            $result.Service | Should -Be 'Microsoft Defender for Cloud Apps'
            $result.IsEnabled | Should -BeTrue
            $result.IsDefenderForCloudAppsEnabled | Should -BeTrue
        }
    }

    It 'returns Insider Risk indicator limits through the live-backed settings route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'InsiderRisk' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    variantLimits = [pscustomobject]@{
                        overallDefLimit         = 100
                        maxDefLimitPerIndicator = 10
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskIndicatorLimit' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewInsiderRiskIndicatorLimit
            $result.VariantOverallLimit | Should -Be 100
            $result.VariantPerIndicatorLimit | Should -Be 10
        }
    }

    It 'returns Insider Risk custom indicators with admin-friendly filtering' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'InsiderRisk' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            displayName = 'USB exfiltration'
                            id          = 'indicator-1'
                            isDeleted   = $false
                            inputConfig = [pscustomobject]@{
                                Type = 'UserDefinedDetection'
                            }
                        },
                        [pscustomobject]@{
                            displayName = 'Legacy indicator'
                            id          = 'indicator-2'
                            isDeleted   = $true
                            inputConfig = [pscustomobject]@{
                                Type = 'UserDefinedDetection'
                            }
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskCustomIndicator' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewInsiderRiskCustomIndicator -Name 'USB*'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'USB exfiltration'
            $result[0].Type | Should -Be 'UserDefinedDetection'

            $deleted = Get-PurviewInsiderRiskCustomIndicator -DeletedOnly
            $deleted | Should -HaveCount 1
            $deleted[0].Id | Should -Be 'indicator-2'
        }
    }

    It 'returns Insider Risk policy scoring defaults with scenario filtering' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewConnection { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111' } }
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'InsiderRisk' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            scenario                              = 'DepartingEmployeeSPV'
                            triggerGroupingCategories             = @('A', 'B')
                            indicatorGroupingCategories           = @('A', 'B', 'C', 'D')
                            extensibleIndicatorGroupingCategories = @()
                            extensibleTriggerGroupingCategories   = @()
                        },
                        [pscustomobject]@{
                            scenario                              = 'DataTheft'
                            triggerGroupingCategories             = @('A')
                            indicatorGroupingCategories           = @('A')
                            extensibleIndicatorGroupingCategories = @('B')
                            extensibleTriggerGroupingCategories   = @()
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInsiderRiskPolicyScoringDefault' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewInsiderRiskPolicyScoringDefault -Scenario 'Departing*'
            $result | Should -HaveCount 1
            $result[0].Scenario | Should -Be 'DepartingEmployeeSPV'
            $result[0].IndicatorGroupingCategoryCount | Should -Be 4
        }
    }

    It 'returns sensitivity labels through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            DisplayName = 'General'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetSensitivityLabel' }

            $result = Get-PurviewSensitivityLabel
            $result.DisplayName | Should -Be 'General'
        }
    }

    It 'returns sensitivity label policies through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Type = 'PublishedSensitivityLabel'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetSensitivityLabelPolicy' }

            $result = Get-PurviewSensitivityLabelPolicy
            $result.Type | Should -Be 'PublishedSensitivityLabel'
        }
    }

    It 'returns auto sensitivity label policies through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name = 'Salesforce'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetAutoSensitivityLabelPolicy' }

            $result = Get-PurviewAutoSensitivityLabelPolicy
            $result.Name | Should -Be 'Salesforce'
        }
    }

    It 'projects DLP settings and groups from one PolicyConfig snapshot' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:dlpSnapshotReads = 0
            Mock Invoke-PurviewRegisteredRoute {
                $script:dlpSnapshotReads++
                $record = if ($script:dlpSnapshotReads -eq 1) {
                    [pscustomobject]@{
                        Revision                      = 'first'
                        EndpointDlpGlobalSettingsPsws = @(
                            '{"Value":"true","Setting":"AdvancedClassificationEnabled"}'
                            '{"Value":" +0042 ","Setting":"DailyBandwidthLimitInMB"}'
                        )
                        DlpAppGroupsPsws              = @('{"Name":"Apps","Apps":[{"Name":"Editor","FfeEnabled":"true"}]}')
                        DlpPrinterGroupsPsws          = @('{"groupName":"Printers","printers":[{"alias":"Office","usbPrinter":"true"}]}')
                        DlpExtensionGroupsPsws        = @('{"groupName":"Extensions","extensions":["txt"]}')
                        DlpRemovableMediaGroupsPsws   = @('{"groupName":"Media","removableMedia":[{"alias":"USB"}]}')
                    }
                }
                else {
                    [pscustomobject]@{
                        Revision                      = 'second'
                        EndpointDlpGlobalSettingsPsws = @('{"Value":"false","Setting":"AdvancedClassificationEnabled"}')
                    }
                }

                [pscustomobject]@{ value = @($record) }
            }

            $result = Get-PurviewDlpSetting -TenantId 'test-tenant'
            $result.value[0].Revision | Should -Be 'first'
            $result.RawPolicyConfig.Revision | Should -Be 'first'
            $result.EndpointDlpSetting.Raw.Revision | Should -Be 'first'
            $result.EndpointDlpSetting.SettingCount | Should -Be 2
            $result.EndpointDlpSetting.AdvancedClassificationEnabled | Should -BeTrue
            $result.EndpointDlpSetting.DailyBandwidthLimitInMb | Should -BeOfType ([int])
            $result.EndpointDlpSetting.DailyBandwidthLimitInMb | Should -Be 42
            $result.ApplicationGroupCount | Should -Be 1
            $result.ApplicationGroups[0].Applications[0].FastFileEnumerationEnabled | Should -BeTrue
            $result.PrinterGroupCount | Should -Be 1
            $result.PrinterGroups[0].Printers[0].UsbPrinter | Should -BeTrue
            $result.FileExtensionGroupCount | Should -Be 1
            $result.FileExtensionGroups[0].Extensions[0] | Should -Be 'txt'
            $result.RemovableMediaGroupCount | Should -Be 1
            $result.RemovableMediaGroups[0].RemovableMedia[0].Alias | Should -Be 'USB'
            Should -Invoke Invoke-PurviewRegisteredRoute -Exactly -Times 1 -ParameterFilter {
                $Name -eq 'GetDlpSetting' -and $TenantId -eq 'test-tenant' -and
                    $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }
            $script:dlpSnapshotReads | Should -Be 1
        }
    }

    It 'rejects <Failure> in the DLP settings projection and returns the envelope with Raw' -ForEach @(
        @{ Failure = 'a failed result status'; FixtureJson = '{"ResultStatus":"Failed","ResultData":[{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Failure = 'a top-level error message'; FixtureJson = '{"error":{"message":"private-service-message"},"ResultData":[{"EndpointDlpGlobalSettingsPsws":[]}]}' }
        @{ Failure = 'record-level error data'; FixtureJson = '{"ResultData":[{"ErrorData":{"ErrorMessage":"private-service-message"},"EndpointDlpGlobalSettingsPsws":[]}]}' }
    ) {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            ConvertFrom-Json -InputObject $FixtureJson
        } -ParameterFilter { $Name -eq 'GetDlpSetting' }

        $tenant = 'test-tenant'
        $failureRecord = { Get-PurviewDlpSetting -TenantId $tenant } |
            Should -Throw '*Purview PolicyConfig reported an unsuccessful settings read*' -PassThru
        ($failureRecord | Out-String) | Should -Not -Match 'private-service-message'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetDlpSetting' -and $PreserveJsonArray -and $RequireHttp200 -and $TenantId -eq $tenant -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
        }

        $raw = Get-PurviewDlpSetting -TenantId $tenant -Raw
        ConvertTo-Json -InputObject $raw -Depth 10 -Compress | Should -BeExactly $FixtureJson
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetDlpSetting' -and $PreserveJsonArray -and -not $RequireHttp200 -and $TenantId -eq $tenant -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
        }
    }

    It 'returns endpoint DLP settings with normalized values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name                         = 'Settings'
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}',
                                '{"Value":" +01000 ","Setting":"DailyBandwidthLimitInMB"}',
                                '{"Value":"1","Setting":"CustomBusinessJustificationNotification"}',
                                '{"Value":"C:\\Temp","Setting":"PathExclusion"}',
                                '{"Value":"false","Setting":"serverDlpEnabled"}',
                                '{"Value":"{\"FileEvidenceIsEnabled\":true,\"NumberOfDaysToRetain\":60,\"Store\":\"CustomerManaged\",\"StorageAccounts\":[{\"Name\":\"DLP\",\"BlobUri\":\"https://getsecurersharedsvcsdia.file.core.windows.net/dlp\"}]}","Setting":"EvidenceStoreSettings"}',
                                '{"Value":"Firefox","Executable":"firefox.exe","Setting":"UnallowedBrowser"}'
                            )
                            DlpRemovableMediaGroupsPsws = @()
                            DlpAppGroupsPsws            = @()
                            SiteGroupsPsws              = @()
                            DlpPrinterGroups            = '{"groups":[]}'
                            DlpNetworkShareGroups       = '{"groups":[]}'
                            DlpExtensionGroups          = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }

            $result = Get-PurviewEndpointDlpSetting
            $result.AdvancedClassificationEnabled | Should -BeTrue
            $result.AuditFileActivityEnabled | Should -BeTrue
            $result.DailyBandwidthLimitInMb | Should -BeOfType ([int])
            $result.DailyBandwidthLimitInMb | Should -Be 1000
            $result.BusinessJustificationModeId | Should -Be 1
            $result.BusinessJustificationMode | Should -Be 'ShowDefaultOptionsAndCustomTextBox'
            $result.OnboardedServerSupportEnabled | Should -BeFalse
            $result.PathExclusions | Should -Be @('C:\Temp')
            $result.EvidenceStoreSettings.FileEvidenceIsEnabled | Should -BeTrue
            $result.EvidenceCollectionEnabled | Should -BeTrue
            $result.EvidenceRetentionInDays | Should -Be 60
            $result.EvidenceStoreType | Should -Be 'CustomerManaged'
            $result.EvidenceStorageAccounts[0].Name | Should -Be 'DLP'
            $result.UnallowedBrowsers[0].Executable | Should -Be 'firefox.exe'
            $result.SettingCount | Should -Be 8
        }
    }

    It 'returns the endpoint audit file activity setting with admin-friendly text' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    AuditFileActivityEnabled = $false
                    SettingsByName           = @{
                        AuditFileActivity = @(
                            [pscustomobject]@{
                                Setting = 'AuditFileActivity'
                                Value   = $false
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpAuditFileActivitySetting
            $result.Enabled | Should -BeFalse
            $result.Description | Should -Be 'File activity is audited for onboarded devices only when they are included in an active policy.'
        }
    }

    It 'returns the endpoint advanced classification setting with normalized values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    AdvancedClassificationEnabled = $true
                    BandwidthLimitEnabled         = $true
                    DailyBandwidthLimitInMb       = 1000
                    SettingsByName                = @{
                        AdvancedClassificationEnabled = @(
                            [pscustomobject]@{
                                Setting = 'AdvancedClassificationEnabled'
                                Value   = $true
                            }
                        )
                        BandwidthLimitEnabled = @(
                            [pscustomobject]@{
                                Setting = 'BandwidthLimitEnabled'
                                Value   = $true
                            }
                        )
                        DailyBandwidthLimitInMB = @(
                            [pscustomobject]@{
                                Setting = 'DailyBandwidthLimitInMB'
                                Value   = 1000
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpAdvancedClassificationSetting
            $result.Enabled | Should -BeTrue
            $result.BandwidthLimitEnabled | Should -BeTrue
            $result.DailyBandwidthLimitInMb | Should -Be 1000
            $result.Description | Should -Be 'Advanced classification scanning and protection is enabled for endpoint DLP.'
        }
    }

    It 'returns Windows endpoint path exclusions with platform metadata' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    DefaultPathExclusionsEnabled    = $true
                    MacDefaultPathExclusionsEnabled = $false
                    SettingsByName                  = [ordered]@{
                        PathExclusion = @(
                            [pscustomobject]@{
                                Setting = 'PathExclusion'
                                Value   = 'C:\Test'
                                Raw     = [pscustomobject]@{
                                    Setting = 'PathExclusion'
                                    Value   = 'C:\Test'
                                }
                            }
                        )
                        MacPathExclusion = @(
                            [pscustomobject]@{
                                Setting = 'MacPathExclusion'
                                Value   = '/opt/test'
                                Raw     = [pscustomobject]@{
                                    Setting = 'MacPathExclusion'
                                    Value   = '/opt/test'
                                }
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpPathExclusion -Platform Windows

            $result | Should -HaveCount 1
            $result[0].Platform | Should -Be 'Windows'
            $result[0].Path | Should -Be 'C:\Test'
            $result[0].DefaultExclusionsEnabled | Should -BeTrue
        }
    }

    It 'returns the endpoint always-on diagnostics setting with normalized values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    TraceEventMonitoringEnabled = $true
                    TraceFileRetentionInDays    = 90
                    TraceFolderSizeLimitInMb    = 1024
                    SettingsByName              = [ordered]@{
                        TraceEventMonitoringEnabled = @(
                            [pscustomobject]@{
                                Setting = 'TraceEventMonitoringEnabled'
                                Value   = $true
                            }
                        )
                        TraceFileRetentionInDays = @(
                            [pscustomobject]@{
                                Setting = 'TraceFileRetentionInDays'
                                Value   = 90
                            }
                        )
                        TraceFolderSizeLimitInMB = @(
                            [pscustomobject]@{
                                Setting = 'TraceFolderSizeLimitInMB'
                                Value   = 1024
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting

            $result.Enabled | Should -BeTrue
            $result.RetentionDays | Should -Be 90
            $result.MaximumStoragePerDeviceInMb | Should -Be 1024
            $result.Description | Should -Be 'Always-on diagnostics is enabled for protected Windows devices.'
            $result.RawSettings | Should -HaveCount 3
        }
    }

    It 'returns the DLP alert aggregation setting from PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            }
            Mock Get-PurviewPolicyConfigState {
                [pscustomobject]@{
                    Record = [pscustomobject]@{
                        IsUserBaseDlpAlertAggregationEnabled = $true
                        AggregationTimeWindowForDlpAlerts    = '15'
                    }
                }
            } -ParameterFilter { $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewDlpAlertAggregationSetting

            $result.Enabled | Should -BeTrue
            $result.AggregationWindowMinutes | Should -Be 15
            $result.Description | Should -Be 'DLP alerts are aggregated per user before new alerts are raised.'
        }
    }

    It 'returns the DLP file quarantine setting from PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Get-PurviewPolicyConfigState {
                [pscustomobject]@{
                    Record = [pscustomobject]@{
                        SpoQuarantineFileSettings = '{"SpoQuarantineLocation":"https://contoso.sharepoint.com/sites/security","SpoQuarantineText":"Files were quarantined by DLP."}'
                    }
                }
            } -ParameterFilter { $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewDlpFileQuarantineSetting

            $result.Enabled | Should -BeTrue
            $result.Location | Should -Be 'https://contoso.sharepoint.com/sites/security'
            $result.Message | Should -Be 'Files were quarantined by DLP.'
            $result.Description | Should -Be 'SharePoint-based DLP file quarantine is configured.'
        }
    }

    It 'returns file quarantine site options with paging and admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id          = 'site-1'
                            displayName = 'Contoso Security'
                            webUrl      = 'https://contoso.sharepoint.com/sites/security'
                            siteCollection = [pscustomobject]@{
                                hostname = 'contoso.sharepoint.com'
                            }
                        }
                    )
                    '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/sites?search=Security&$top=2&$skiptoken=page-2'
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewFileQuarantineSite' -and
                $PlaceholderValues.EncodedSiteSearch -eq 'Security' -and
                $PlaceholderValues.SiteTop -eq '2' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id          = 'site-2'
                            displayName = 'Contoso Admin'
                            webUrl      = 'https://contoso.sharepoint.com/sites/admin'
                            siteCollection = [pscustomobject]@{
                                hostname = 'contoso.sharepoint.com'
                            }
                        }
                    )
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/msgraph/v1.0/sites?search=Security&$top=2&$skiptoken=page-2' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }

            $result = Get-PurviewFileQuarantineSite -Search 'Security' -Top 2 -Name '*Admin*'

            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Contoso Admin'
            $result[0].WebUrl | Should -Be 'https://contoso.sharepoint.com/sites/admin'
            $result[0].HostName | Should -Be 'contoso.sharepoint.com'
            $result[0].Raw.id | Should -Be 'site-2'
        }
    }

    It 'returns custom DLP email templates from the dedicated route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            TemplateId  = 'Template-1'
                            Name        = 'IncidentNotice'
                            DisplayName = 'Incident notice'
                            Subject     = 'Contoso DLP incident'
                            Locale      = 'en-US'
                            Description = 'Sent to impacted users.'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDlpEmailTemplate' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewDlpEmailTemplate -Name 'Incident*'

            $result | Should -HaveCount 1
            $result[0].TemplateId | Should -Be 'Template-1'
            $result[0].DisplayName | Should -Be 'Incident notice'
            $result[0].Subject | Should -Be 'Contoso DLP incident'
        }
    }

    It 'returns Information Barriers analytics settings from the overview route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'informationbarrieroverviewpurview@mip'
                }
            } -ParameterFilter { $Page -eq 'InformationBarrier' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            TenantId       = '11111111-1111-1111-1111-111111111111'
                            TenantSettings = [pscustomobject]@{
                                IsRiskSpotlightingAnalyticsEnabled = 'true'
                            }
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInformationBarrierAnalyticsSetting' -and $Headers['x-clientpage'] -eq 'informationbarrieroverviewpurview@mip' }

            $result = Get-PurviewInformationBarrierAnalyticsSetting

            $result.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
            $result.RiskSpotlightingAnalyticsEnabled | Should -BeTrue
            $result.Description | Should -Be 'Information Barriers risk spotlighting analytics is enabled.'
        }
    }

    It 'returns Information Barriers segments from the segment list route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'informationbarriersegmentspurview@mip'
                }
            } -ParameterFilter { $Page -eq 'InformationBarrier' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name                   = 'Research'
                            DisplayName            = 'Research segment'
                            Identity               = 'contoso.onmicrosoft.com/Configuration/Organization Segments/Research'
                            Guid                   = '22222222-2222-2222-2222-222222222222'
                            ExoSegmentId           = '33333333-3333-3333-3333-333333333333'
                            UserGroupFilter        = 'Department -eq ''Research'''
                            Description            = 'Research users'
                            SegmentType            = 'Filter'
                            State                  = 'Active'
                            Mode                   = 'Enforced'
                            Enabled                = $true
                            IsValid                = $true
                            ReadOnly               = $false
                            Priority               = 20
                            Workload               = 'Exchange'
                            MembersCount           = 12
                            DistributionStatus     = 'Succeeded'
                            CreatedBy              = 'admin@contoso.com'
                            LastModifiedBy         = 'admin@contoso.com'
                            LastModifiedDateTime   = '2026-05-30T12:00:00Z'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInformationBarrierSegment' -and $Headers['x-clientpage'] -eq 'informationbarriersegmentspurview@mip' }

            $result = Get-PurviewInformationBarrierSegment -Name 'Research*'

            $result | Should -HaveCount 1
            $result[0].SegmentId | Should -Be '33333333-3333-3333-3333-333333333333'
            $result[0].DisplayName | Should -Be 'Research segment'
            $result[0].MembersCount | Should -Be 12
            $result[0].State | Should -Be 'Active'
            $result[0].Guid | Should -Be '22222222-2222-2222-2222-222222222222'
            $result[0].Mode | Should -Be 'Enforced'
            $result[0].Enabled | Should -BeTrue
            $result[0].DistributionStatus | Should -Be 'Succeeded'
        }
    }

    It 'returns Information Barriers policies from the policy list route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'informationbarrierpoliciespurview@mip'
                }
            } -ParameterFilter { $Page -eq 'InformationBarrier' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name                 = 'Research-HR'
                            DisplayName          = 'Research / HR blocker'
                            Identity             = 'contoso.onmicrosoft.com/Configuration/Information Barrier Policies/Research-HR'
                            Guid                 = '44444444-4444-4444-4444-444444444444'
                            ExoPolicyId          = '55555555-5555-5555-5555-555555555555'
                            State                = 'Active'
                            AssignedSegment      = 'Research'
                            SegmentsBlocked      = @('HumanResources')
                            ApplicationMode      = 'Block'
                            BlockCommunication   = $true
                            BlockVisibility      = $true
                            ModerationAllowed    = $false
                            Mode                 = 'Enforced'
                            Enabled              = $true
                            Priority             = 10
                            DistributionStatus   = 'Succeeded'
                            Description          = 'Blocks collaboration between research and HR.'
                            LastModifiedDateTime = '2026-05-30T13:00:00Z'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInformationBarrierPolicy' -and $Headers['x-clientpage'] -eq 'informationbarrierpoliciespurview@mip' }

            $result = Get-PurviewInformationBarrierPolicy -Name 'Research*'

            $result | Should -HaveCount 1
            $result[0].PolicyId | Should -Be '55555555-5555-5555-5555-555555555555'
            $result[0].SegmentA | Should -Be 'Research'
            $result[0].SegmentB | Should -Be 'HumanResources'
            $result[0].ApplicationMode | Should -Be 'Block'
            $result[0].AssignedSegment | Should -Be 'Research'
            $result[0].SegmentsBlocked | Should -Be @('HumanResources')
            $result[0].BlockCommunication | Should -BeTrue
            $result[0].DistributionStatus | Should -Be 'Succeeded'
        }
    }

    It 'returns Information Barriers policy applications from the applications route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'informationbarrierapplicationspurview@mip'
                }
            } -ParameterFilter { $Page -eq 'InformationBarrier' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Id           = 'job-1'
                            Status       = 'Completed'
                            Progress     = '100%'
                            CreationTime = '2026-05-30T13:15:00Z'
                            StartTime    = '2026-05-30T13:16:00Z'
                            EndTime      = '2026-05-30T13:17:00Z'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewInformationBarrierPolicyApplicationStatus' -and $Headers['x-clientpage'] -eq 'informationbarrierapplicationspurview@mip' }

            $result = Get-PurviewInformationBarrierPolicyApplication -Status 'Comp*'

            $result | Should -HaveCount 1
            $result[0].ApplicationId | Should -Be 'job-1'
            $result[0].Status | Should -Be 'Completed'
            $result[0].Progress | Should -Be '100%'
            $result[0].EndTime | Should -Be ([datetime]'2026-05-30T13:17:00Z')
        }
    }

    It 'creates Information Barriers segments through New-OrganizationSegment' {
        InModuleScope PurviewInternals {
            $script:lastInformationBarrierSegmentMutation = $null

            Mock Invoke-PurviewAdminApiCommand {
                $script:lastInformationBarrierSegmentMutation = [pscustomobject]@{
                    CmdletName        = $CmdletName
                    RefererPath       = $RefererPath
                    ClientPage        = $ClientPage
                    Parameters        = $Parameters
                    AdditionalHeaders = $AdditionalHeaders
                }

                [pscustomobject]@{}
            }
            Mock Get-PurviewInformationBarrierSegment {
                @(
                    [pscustomobject]@{
                        Name        = 'Research'
                        DisplayName = 'Research'
                        SegmentId   = '33333333-3333-3333-3333-333333333333'
                    }
                )
            }

            $result = New-PurviewInformationBarrierSegment -Name 'Research' -UserGroupFilter "Department -eq 'Research'" -PassThru -Confirm:$false

            $result.SegmentId | Should -Be '33333333-3333-3333-3333-333333333333'
            $script:lastInformationBarrierSegmentMutation.CmdletName | Should -Be 'New-OrganizationSegment'
            $script:lastInformationBarrierSegmentMutation.RefererPath | Should -Be '/informationbarrier/segments'
            $script:lastInformationBarrierSegmentMutation.ClientPage | Should -Be 'informationbarriersegmentspurview@mip'
            $script:lastInformationBarrierSegmentMutation.Parameters.UserGroupFilter | Should -Be "Department -eq 'Research'"
            $script:lastInformationBarrierSegmentMutation.AdditionalHeaders['x-servicetype'] | Should -Be 'Ucc'
            $script:lastInformationBarrierSegmentMutation.AdditionalHeaders['x-clientpkgversion'] | Should -Be '1.1.722.14'
        }
    }

    It 'removes Information Barriers segments through Remove-OrganizationSegment' {
        InModuleScope PurviewInternals {
            $script:lastInformationBarrierSegmentRemoval = $null

            Mock Get-PurviewInformationBarrierSegment {
                @(
                    [pscustomobject]@{
                        Name        = 'Research'
                        DisplayName = 'Research'
                        SegmentId   = '33333333-3333-3333-3333-333333333333'
                        Guid        = '22222222-2222-2222-2222-222222222222'
                        ExoSegmentId = '33333333-3333-3333-3333-333333333333'
                    }
                )
            }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastInformationBarrierSegmentRemoval = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }

                [pscustomobject]@{}
            }

            Remove-PurviewInformationBarrierSegment -Identity '22222222-2222-2222-2222-222222222222' -Confirm:$false

            $script:lastInformationBarrierSegmentRemoval.CmdletName | Should -Be 'Remove-OrganizationSegment'
            $script:lastInformationBarrierSegmentRemoval.Parameters.Identity | Should -Be '22222222-2222-2222-2222-222222222222'
        }
    }

    It 'creates Information Barriers policies through New-InformationBarrierPolicy' {
        InModuleScope PurviewInternals {
            $script:lastInformationBarrierPolicyMutation = $null

            Mock Invoke-PurviewAdminApiCommand {
                $script:lastInformationBarrierPolicyMutation = [pscustomobject]@{
                    CmdletName        = $CmdletName
                    RefererPath       = $RefererPath
                    ClientPage        = $ClientPage
                    Parameters        = $Parameters
                    AdditionalHeaders = $AdditionalHeaders
                }

                [pscustomobject]@{}
            }
            Mock Get-PurviewInformationBarrierPolicy {
                @(
                    [pscustomobject]@{
                        Name        = 'Research-HR'
                        DisplayName = 'Research-HR'
                        PolicyId    = '55555555-5555-5555-5555-555555555555'
                    }
                )
            }

            $result = New-PurviewInformationBarrierPolicy -Name 'Research-HR' -AssignedSegment 'Research' -SegmentsBlocked 'HumanResources' -PassThru -Confirm:$false

            $result.PolicyId | Should -Be '55555555-5555-5555-5555-555555555555'
            $script:lastInformationBarrierPolicyMutation.CmdletName | Should -Be 'New-InformationBarrierPolicy'
            $script:lastInformationBarrierPolicyMutation.ClientPage | Should -Be 'informationbarrierpoliciespurview@mip'
            $script:lastInformationBarrierPolicyMutation.Parameters.AssignedSegment | Should -Be 'Research'
            $script:lastInformationBarrierPolicyMutation.Parameters.SegmentsBlocked | Should -Be @('HumanResources')
            $script:lastInformationBarrierPolicyMutation.Parameters.Force | Should -Be 'true'
            $script:lastInformationBarrierPolicyMutation.Parameters.State | Should -Be 'Active'
        }
    }

    It 'disables Information Barriers policies through Set-InformationBarrierPolicy' {
        InModuleScope PurviewInternals {
            $script:lastInformationBarrierPolicyDisable = $null

            Mock Get-PurviewInformationBarrierPolicy {
                if ($null -eq $script:lastInformationBarrierPolicyDisable) {
                    @(
                        [pscustomobject]@{
                            DisplayName = 'Research-HR'
                            PolicyId    = '55555555-5555-5555-5555-555555555555'
                            Guid        = '44444444-4444-4444-4444-444444444444'
                            ExoPolicyId = '55555555-5555-5555-5555-555555555555'
                            State       = 'Active'
                        }
                    )
                }
                else {
                    @(
                        [pscustomobject]@{
                            DisplayName = 'Research-HR'
                            PolicyId    = '55555555-5555-5555-5555-555555555555'
                            Guid        = '44444444-4444-4444-4444-444444444444'
                            ExoPolicyId = '55555555-5555-5555-5555-555555555555'
                            State       = 'Inactive'
                        }
                    )
                }
            }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastInformationBarrierPolicyDisable = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }

                [pscustomobject]@{}
            }

            $result = Disable-PurviewInformationBarrierPolicy -Identity '44444444-4444-4444-4444-444444444444' -PassThru -Confirm:$false

            $result.State | Should -Be 'Inactive'
            $script:lastInformationBarrierPolicyDisable.CmdletName | Should -Be 'Set-InformationBarrierPolicy'
            $script:lastInformationBarrierPolicyDisable.Parameters.Identity | Should -Be '44444444-4444-4444-4444-444444444444'
            $script:lastInformationBarrierPolicyDisable.Parameters.State | Should -Be 'Inactive'
            $script:lastInformationBarrierPolicyDisable.Parameters.Force | Should -Be 'true'
        }
    }

    It 'requires policies to be inactive before removal' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewInformationBarrierPolicy {
                @(
                    [pscustomobject]@{
                        DisplayName = 'Research-HR'
                        PolicyId    = '55555555-5555-5555-5555-555555555555'
                        Guid        = '44444444-4444-4444-4444-444444444444'
                        State       = 'Active'
                    }
                )
            }
            Mock Invoke-PurviewAdminApiCommand

            { Remove-PurviewInformationBarrierPolicy -Identity '44444444-4444-4444-4444-444444444444' -Confirm:$false } | Should -Throw "Information Barriers policy 'Research-HR' is Active. Call Disable-PurviewInformationBarrierPolicy first."
            Should -Invoke Invoke-PurviewAdminApiCommand -Times 0
        }
    }

    It 'removes Information Barriers policies through Remove-InformationBarrierPolicy' {
        InModuleScope PurviewInternals {
            $script:lastInformationBarrierPolicyRemoval = $null

            Mock Get-PurviewInformationBarrierPolicy {
                @(
                    [pscustomobject]@{
                        DisplayName = 'Research-HR'
                        PolicyId    = '55555555-5555-5555-5555-555555555555'
                        Guid        = '44444444-4444-4444-4444-444444444444'
                        ExoPolicyId = '55555555-5555-5555-5555-555555555555'
                        State       = 'Inactive'
                    }
                )
            }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastInformationBarrierPolicyRemoval = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }

                [pscustomobject]@{}
            }

            Remove-PurviewInformationBarrierPolicy -Identity '44444444-4444-4444-4444-444444444444' -Confirm:$false

            $script:lastInformationBarrierPolicyRemoval.CmdletName | Should -Be 'Remove-InformationBarrierPolicy'
            $script:lastInformationBarrierPolicyRemoval.Parameters.Identity | Should -Be '44444444-4444-4444-4444-444444444444'
        }
    }

    It 'translates Information Barriers policy application throttling into a clear error' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewAdminApiCommand {
                [pscustomobject]@{
                    ErrorData = [pscustomobject]@{
                        ErrorMessage = 'FrequentApplyJobSubmissionException|A recent apply job is still being processed.'
                    }
                }
            }

            { Start-PurviewInformationBarrierPolicyApplication -Confirm:$false } | Should -Throw 'Information Barriers policy application was throttled by the service. Wait before submitting another apply request.'
        }
    }

    It 'searches Activity Explorer records from the analytics route' {
        InModuleScope PurviewInternals {
            $script:lastActivityExplorerPath = $null
            $script:lastActivityExplorerBody = $null

            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest {
                $script:lastActivityExplorerPath = $Path
                $script:lastActivityExplorerBody = ConvertFrom-Json -InputObject $Body
                [pscustomobject]@{
                    LastPage   = $true
                    ResultData = @(
                        '{"RecordIdentity":"Record-1","Activity":"Archive created","ActivityId":"ArchiveCreated","Happened":"2026-06-02T10:00:00Z","User":"nathan@contoso.com","Workload":"Endpoint devices","ItemName":"C:\\Temp\\sample.zip","FilePath":"C:\\Temp\\sample.zip","TargetFilePath":"C:\\Temp\\sample.zip","FileExtension":"zip","FileType":"Archive","Platform":"Windows","DeviceName":"desktop-01","Application":"node.exe","EnforcementMode":"Audit","JitTriggered":false,"AssociatedAdminUnits":["au-1"]}'
                        '{"RecordIdentity":"Record-2"}'
                    )
                }
            }

            $result = @(Search-PurviewActivityExplorer -StartTime ([datetime]'2026-06-01T00:00:00Z') -EndTime ([datetime]'2026-06-02T00:00:00Z') -TenantId '11111111-1111-1111-1111-111111111111' |
                ForEach-Object { $_ })

            $result | Should -HaveCount 2
            $result[1].RecordIdentity | Should -Be 'Record-2'
            $result[0].RecordIdentity | Should -Be 'Record-1'
            $result[0].Activity | Should -Be 'Archive created'
            $result[0].DeviceName | Should -Be 'desktop-01'
            $result[0].AssociatedAdminUnits | Should -Be @('au-1')
            $script:lastActivityExplorerPath | Should -BeExactly '/apiproxy/di/search/LabelAnalyticsActivityData?tenantid=11111111-1111-1111-1111-111111111111&startTime=2026-06-01T00%3A00%3A00.000Z&endTime=2026-06-02T00%3A00%3A00.000Z&StoreType=DataInsightsKusto'
            $script:lastActivityExplorerBody.PageSize | Should -Be 100
            $script:lastActivityExplorerBody.QueryFilter.Filter.Value | Should -Be 'Any'
            $script:lastActivityExplorerBody.WaterMark | Should -Be ''
            $result.PSObject.Properties.Name | Should -Not -Contain 'NextPageParameters'
        }
    }

    It 'resumes Activity Explorer with the same default UTC window and stops on LastPage' {
        InModuleScope PurviewInternals {
            $script:activityExplorerRequests = [System.Collections.Generic.List[object]]::new()
            Mock Get-PurviewPortalRequestHeader {
                @{
                    Referer        = "https://purview.microsoft.com$RefererPath"
                    'x-clientpage' = $ClientPage
                }
            }
            Mock Invoke-PurviewPageRequest {
                $parsedBody = ConvertFrom-Json -InputObject $Body
                $script:activityExplorerRequests.Add(@{ Path = $Path; Body = $parsedBody })
                switch -CaseSensitive ($parsedBody.WaterMark) {
                    '' {
                        ConvertFrom-Json '{"LastPage":false,"WaterMark":" opaque+cursor/= ","RecordCount":1,"ResultData":["{\"RecordIdentity\":\"page-one-record\"}"]}'
                    }
                    ' opaque+cursor/= ' {
                        ConvertFrom-Json '{"LastPage":true,"WaterMark":"terminal-watermark","RecordCount":1,"ResultData":["{\"RecordIdentity\":\"page-two-record\"}"]}'
                    }
                    default { throw 'Unexpected Activity Explorer watermark.' }
                }
            }

            $beforeSearch = [datetime]::UtcNow
            $page = PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111' -PageSize 1 -AsPage
            $afterSearch = [datetime]::UtcNow

            $page.HasMorePages | Should -BeTrue
            ($page.Records -is [array]) | Should -BeTrue
            $page.Records.Count | Should -Be 1
            $page.Records[0].RecordIdentity | Should -Be 'page-one-record'
            $next = $page.NextPageParameters
            $next.EndTime.Kind | Should -Be ([DateTimeKind]::Utc)
            ($next.EndTime -ge $beforeSearch -and $next.EndTime -le $afterSearch) | Should -BeTrue
            $next.StartTime | Should -Be $next.EndTime.AddDays(-1)

            $page = PurviewInternals\Search-PurviewActivityExplorer @next

            $page.Records.Count | Should -Be 1
            $page.Records[0].RecordIdentity | Should -Be 'page-two-record'
            $page.HasMorePages | Should -BeFalse
            $page.NextPageParameters | Should -BeNullOrEmpty
            $script:activityExplorerRequests.Count | Should -Be 2
            $first, $second = $script:activityExplorerRequests
            $first.Path | Should -Match '^/apiproxy/di/search/LabelAnalyticsActivityData\?tenantid=11111111-1111-1111-1111-111111111111&startTime=.+&endTime=.+&StoreType=DataInsightsKusto$'
            $first.Body.QueryFilter.Filter.Value | Should -BeExactly 'Any'
            $first.Body.SortBy[0].key | Should -BeExactly 'CreationTime'
            $first.Body.SortBy[0].value | Should -BeExactly 'Descending'
            $first.Body.WaterMark | Should -BeExactly ''
            $first.Body.PageSize | Should -Be 1
            Should -Invoke Get-PurviewPortalRequestHeader -Exactly -Times 2 -ParameterFilter {
                $TenantId -eq '11111111-1111-1111-1111-111111111111' -and
                $RefererPath -ceq '/datalossprevention/activityexplorer' -and
                $ClientPage -ceq 'datalosspreventionactivityexplorer@mip'
            }
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 2 -ParameterFilter {
                $Method -eq 'Post' -and $ContentType -ceq 'text/plain' -and $PreserveJsonArray -and
                $Headers['referer'] -ceq 'https://purview.microsoft.com/datalossprevention/activityexplorer' -and
                $Headers['x-clientpage'] -ceq 'datalosspreventionactivityexplorer@mip' -and
                $Headers['x-featurename'] -ceq 'MIPActivityExplorer' -and
                $Body -is [string] -and
                $Body -ceq (ConvertTo-Json -InputObject (ConvertFrom-Json -InputObject $Body) -Depth 10 -Compress)
            }
            $second.Path | Should -BeExactly $first.Path
            $second.Body.WaterMark | Should -BeExactly ' opaque+cursor/= '
            $second.Body.PageSize | Should -Be 1
            ($second.Body.QueryFilter | ConvertTo-Json -Compress) | Should -BeExactly ($first.Body.QueryFilter | ConvertTo-Json -Compress)
            ($second.Body.SortBy | ConvertTo-Json -Compress) | Should -BeExactly ($first.Body.SortBy | ConvertTo-Json -Compress)
        }
    }

    It 'returns a single terminal Activity Explorer page with an empty records array' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest {
                ConvertFrom-Json '{"LastPage":true,"WaterMark":"","ResultData":[]}'
            }

            $pages = @(PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111' -AsPage)
            $pages.Count | Should -Be 1
            ($pages[0].Records -is [array]) | Should -BeTrue
            $pages[0].Records.Count | Should -Be 0
            $pages[0].HasMorePages | Should -BeFalse
            $pages[0].NextPageParameters | Should -Be $null

            $records = @(PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111')
            $records.Count | Should -Be 0
        }
    }

    It 'propagates the first Activity Explorer dispatch failure without emitting a page' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest { throw 'Synthetic HTTP 400' }

            $pages = [System.Collections.Generic.List[object]]::new()
            {
                PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111' -AsPage |
                    ForEach-Object { $pages.Add($_) }
            } | Should -Throw '*Synthetic HTTP 400*'
            $pages.Count | Should -Be 0
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 1
        }
    }

    It 'keeps the last successful Activity Explorer continuation usable after a failed resume' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest {
                throw 'Synthetic page-two failure'
            }
            Mock Invoke-PurviewPageRequest {
                ConvertFrom-Json '{"LastPage":false,"WaterMark":"captured-cursor","ResultData":["{\"RecordIdentity\":\"first-record\"}"]}'
            } -ParameterFilter { (ConvertFrom-Json -InputObject $Body).WaterMark -ceq '' }

            $page = PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111' -AsPage
            $next = $page.NextPageParameters
            $savedParameters = $next.Clone()
            $pages = [System.Collections.Generic.List[object]]::new()
            {
                PurviewInternals\Search-PurviewActivityExplorer @next | ForEach-Object { $pages.Add($_) }
            } | Should -Throw '*Synthetic page-two failure*'

            $pages.Count | Should -Be 0
            $page.Records[0].RecordIdentity | Should -Be 'first-record'
            $page.HasMorePages | Should -BeTrue
            $next.Count | Should -Be $savedParameters.Count
            foreach ($key in $savedParameters.Keys) {
                $page.NextPageParameters[$key] | Should -BeExactly $savedParameters[$key]
            }
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 2
            Should -Invoke Invoke-PurviewPageRequest -Exactly -Times 1 -ParameterFilter { (ConvertFrom-Json -InputObject $Body).WaterMark -ceq 'captured-cursor' }
        }
    }

    It 'rejects an Activity Explorer page with <Name>' -ForEach @(
        @{ Name = 'missing LastPage'; ResponseJson = '{"ResultData":[]}'; ErrorMessage = '*usable page with LastPage and ResultData*' }
        @{ Name = 'string LastPage'; ResponseJson = '{"LastPage":"true","ResultData":[]}'; ErrorMessage = '*usable page with LastPage and ResultData*' }
        @{ Name = 'missing ResultData'; ResponseJson = '{"LastPage":true}'; ErrorMessage = '*usable page with LastPage and ResultData*' }
        @{ Name = 'object ResultData'; ResponseJson = '{"LastPage":true,"ResultData":{}}'; ErrorMessage = '*usable page with LastPage and ResultData*' }
        @{ Name = 'missing WaterMark on a nonterminal page'; ResponseJson = '{"LastPage":false,"ResultData":[]}'; ErrorMessage = '*did not return a usable WaterMark*' }
        @{ Name = 'null WaterMark on a nonterminal page'; ResponseJson = '{"LastPage":false,"WaterMark":null,"ResultData":[]}'; ErrorMessage = '*did not return a usable WaterMark*' }
        @{ Name = 'blank WaterMark on a nonterminal page'; ResponseJson = '{"LastPage":false,"WaterMark":" ","ResultData":[]}'; ErrorMessage = '*did not return a usable WaterMark*' }
        @{ Name = 'numeric WaterMark on a nonterminal page'; ResponseJson = '{"LastPage":false,"WaterMark":1,"ResultData":[]}'; ErrorMessage = '*did not return a usable WaterMark*' }
        @{ Name = 'a service error in a valid-looking envelope'; ResponseJson = '{"LastPage":true,"ResultData":[],"ErrorData":{"ErrorMessage":"Synthetic service failure"}}'; ErrorMessage = 'Activity Explorer search is unavailable.' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ResponseJson = $ResponseJson; ErrorMessage = $ErrorMessage } {
            param($ResponseJson, $ErrorMessage)

            $response = ConvertFrom-Json $ResponseJson
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewPageRequest { $response }

            { PurviewInternals\Search-PurviewActivityExplorer -TenantId '11111111-1111-1111-1111-111111111111' -AsPage } |
                Should -Throw $ErrorMessage
        }
    }

    It 'returns endpoint just-in-time protection from the dedicated route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                    'x-xsrf-token' = 'token'
                }
            } -ParameterFilter { $Page -eq 'JustInTimeProtection' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name                = 'Jit'
                            Identity            = 'Jit'
                            Mode                = 'Enable'
                            Enabled             = $true
                            EndpointConfig      = '{"JitFallbackAction":"Allow","IsJitCustomNotificationEnabled":false}'
                            EndpointDlpLocation = @(
                                [pscustomobject]@{
                                    Name        = 'All'
                                    DisplayName = 'All devices'
                                }
                            )
                            Workload            = 'EndpointDevices'
                            PolicyCategory      = 'DeviceSettings'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewEndpointDlpJustInTimeProtection' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewEndpointDlpJustInTimeProtectionSetting

            $result.Enabled | Should -BeTrue
            $result.Status | Should -Be 'Enabled'
            $result.FallbackAction | Should -Be 'Allow'
            $result.EndpointScope | Should -Be @('All')
            $result.EndpointScopeDisplayName | Should -Be @('All devices')
            $result.Description | Should -Be 'Endpoint DLP just-in-time protection is enabled.'
        }
    }

    It 'returns DLP-triggered Power Automate workflows from the dedicated route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id         = '/providers/Microsoft.ProcessSimple/environments/~default/flows/11111111-1111-1111-1111-111111111111'
                            name       = '11111111-1111-1111-1111-111111111111'
                            properties = [pscustomobject]@{
                                displayName       = 'DLP alert workflow'
                                state             = 'Started'
                                provisioningMethod = 'FromDefinition'
                                createdTime       = '2026-06-01T10:00:00Z'
                                lastModifiedTime  = '2026-06-02T10:00:00Z'
                                definitionSummary = [pscustomobject]@{
                                    triggers = @(
                                        [pscustomobject]@{
                                            api         = [pscustomobject]@{
                                                name = 'shared_microsoft365compliance'
                                            }
                                            operationId = 'OnDlpRuleMatch'
                                        }
                                    )
                                }
                            }
                        },
                        [pscustomobject]@{
                            id         = '/providers/Microsoft.ProcessSimple/environments/~default/flows/22222222-2222-2222-2222-222222222222'
                            name       = '22222222-2222-2222-2222-222222222222'
                            properties = [pscustomobject]@{
                                displayName = 'Other workflow'
                                state       = 'Stopped'
                            }
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDlpPowerAutomateWorkflow' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewDlpPowerAutomateWorkflow -Name '*alert*'

            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'DLP alert workflow'
            $result[0].EnvironmentName | Should -Be '~default'
            $result[0].TriggerApiName | Should -Be 'shared_microsoft365compliance'
            $result[0].TriggerOperationId | Should -Be 'OnDlpRuleMatch'
        }
    }

    It 'returns the endpoint on-demand diagnostics collection setting from the dedicated route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                    'x-xsrf-token' = 'token'
                }
            } -ParameterFilter { $Page -eq 'DeviceDiagnostics' }
            Mock Invoke-PurviewPageRequest {
                [pscustomobject]@{
                    isEnabled = $true
                }
            } -ParameterFilter { $Method -eq 'Get' -and $Path -eq '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewEndpointDlpOnDemandDiagnosticsSetting

            $result.Enabled | Should -BeTrue
            $result.Description | Should -Be 'On-demand diagnostics collection (preview) is enabled for endpoint DLP devices.'
            $result.Raw.isEnabled | Should -BeTrue
        }
    }

    It 'updates endpoint always-on diagnostics retention through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"TraceEventMonitoringEnabled"}',
                                '{"Value":"90","Setting":"TraceFileRetentionInDays"}',
                                '{"Value":"1024","Setting":"TraceFolderSizeLimitInMB"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    TraceEventMonitoringEnabled = $true
                    TraceFileRetentionInDays    = 90
                    TraceFolderSizeLimitInMb    = 1024
                }
            }
            Mock Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
                [pscustomobject]@{
                    Enabled                     = $true
                    RetentionDays               = 60
                    MaximumStoragePerDeviceInMb = 1024
                }
            }

            $result = Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -RetentionDays 60 -PassThru -Confirm:$false

            $result.RetentionDays | Should -Be 60
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceEventMonitoringEnabled' })[0].Value) | Should -Be 'true'
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFileRetentionInDays' })[0].Value) | Should -Be '60'
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFolderSizeLimitInMB' })[0].Value) | Should -Be '1024'
        }
    }

    It 'updates endpoint always-on diagnostics storage through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:lastEndpointDlpMutation = $null
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                if ($script:lastEndpointDlpMutation) {
                    return [pscustomobject]@{ ResultData = @([pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = $script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws
                    }) }
                }
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"TraceEventMonitoringEnabled"}',
                                '{"Value":"90","Setting":"TraceFileRetentionInDays"}',
                                '{"Value":"1024","Setting":"TraceFolderSizeLimitInMB"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -MaximumStoragePerDeviceInMb 1100 -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFolderSizeLimitInMB' })[0].Value) | Should -Be '1100'
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFileRetentionInDays' })[0].Value) | Should -Be '90'
        }
    }

    It 'updates endpoint always-on diagnostics enabled state through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"TraceEventMonitoringEnabled"}',
                                '{"Value":"90","Setting":"TraceFileRetentionInDays"}',
                                '{"Value":"1024","Setting":"TraceFolderSizeLimitInMB"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    TraceEventMonitoringEnabled = $true
                    TraceFileRetentionInDays    = 90
                    TraceFolderSizeLimitInMb    = 1024
                }
            }
            Mock Get-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
                [pscustomobject]@{
                    Enabled                     = $false
                    RetentionDays               = 90
                    MaximumStoragePerDeviceInMb = 1024
                }
            }

            $result = Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting -Enabled $false -PassThru -Confirm:$false

            $result.Enabled | Should -BeFalse
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceEventMonitoringEnabled' })[0].Value) | Should -Be 'false'
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFileRetentionInDays' })[0].Value) | Should -Be '90'
            (@($mutatedSettings | Where-Object { $_.Setting -eq 'TraceFolderSizeLimitInMB' })[0].Value) | Should -Be '1024'
        }
    }

    It 'updates endpoint on-demand diagnostics collection through the dedicated page route' {
        InModuleScope PurviewInternals {
            $script:lastOnDemandDiagnosticsMutation = $null

            Mock Get-PurviewEndpointDlpOnDemandDiagnosticsSetting {
                [pscustomobject]@{
                    Enabled     = $false
                    Description = 'On-demand diagnostics collection (preview) is disabled for endpoint DLP devices.'
                    Raw         = [pscustomobject]@{
                        isEnabled = $false
                    }
                }
            }
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                    'x-xsrf-token' = 'token'
                }
            } -ParameterFilter { $Page -eq 'DeviceDiagnostics' }
            Mock Invoke-PurviewPageRequest {
                $script:lastOnDemandDiagnosticsMutation = $Body
                [pscustomobject]@{
                    isEnabled = $true
                }
            } -ParameterFilter { $Method -eq 'Post' -and $Path -eq '/apiproxy/edlp/dlpInternalApi/api/cloud/dlp/logCollectionsSetting' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Set-PurviewEndpointDlpOnDemandDiagnosticsSetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $result.Description | Should -Be 'On-demand diagnostics collection (preview) is enabled for endpoint DLP devices.'
            $script:lastOnDemandDiagnosticsMutation.isEnabled | Should -BeTrue
            $script:lastOnDemandDiagnosticsMutation.customError | Should -BeTrue
        }
    }

    It 'updates DLP alert aggregation through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:lastDlpAlertAggregationMutation = $null

            Mock Get-PurviewDlpAlertAggregationSetting {
                [pscustomobject]@{
                    Enabled                  = $false
                    AggregationWindowMinutes = $null
                    Raw                      = [pscustomobject]@{
                        IsUserBaseDlpAlertAggregationEnabled = $false
                    }
                }
            }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastDlpAlertAggregationMutation = $Parameters
            }
            Mock Get-PurviewDlpAlertAggregationSetting {
                [pscustomobject]@{
                    Enabled                  = $true
                    AggregationWindowMinutes = 15
                    Raw                      = [pscustomobject]@{
                        IsUserBaseDlpAlertAggregationEnabled = $true
                        AggregationTimeWindowForDlpAlerts    = '15'
                    }
                }
            } -ParameterFilter { $null -ne $script:lastDlpAlertAggregationMutation }

            $result = Set-PurviewDlpAlertAggregationSetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $result.AggregationWindowMinutes | Should -Be 15
            $script:lastDlpAlertAggregationMutation.IsUserBaseDlpAlertAggregationEnabled | Should -BeTrue
            $script:lastDlpAlertAggregationMutation.AggregationTimeWindowForDlpAlerts | Should -Be '15'
        }
    }

    It 'updates the DLP file quarantine setting through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:lastDlpFileQuarantineMutation = $null

            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        WhenChangedUTC = '2026-01-02T03:04:05.1200000Z'
                        SiteGroupsPsws = @()
                        EndpointDlpGlobalSettingsPsws = @()
                    })
                }
            }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastDlpFileQuarantineMutation = $Parameters
            }
            Mock Get-PurviewDlpFileQuarantineSetting {
                [pscustomobject]@{
                    Enabled     = $true
                    Location    = 'https://contoso.sharepoint.com/sites/security'
                    Message     = 'Files were quarantined by DLP.'
                    Raw         = [pscustomobject]@{
                        SpoQuarantineLocation = 'https://contoso.sharepoint.com/sites/security'
                        SpoQuarantineText     = 'Files were quarantined by DLP.'
                    }
                }
            } -ParameterFilter { $null -ne $script:lastDlpFileQuarantineMutation }

            $result = Set-PurviewDlpFileQuarantineSetting -Location 'https://contoso.sharepoint.com/sites/security' -Message 'Files were quarantined by DLP.' -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $result.Location | Should -Be 'https://contoso.sharepoint.com/sites/security'
            $script:lastDlpFileQuarantineMutation.SpoQuarantineLocation | Should -Be 'https://contoso.sharepoint.com/sites/security'
            $script:lastDlpFileQuarantineMutation.SpoQuarantineText | Should -Be 'Files were quarantined by DLP.'
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 1 -Exactly
            Should -Invoke Get-PurviewDlpFileQuarantineSetting -Times 1 -Exactly
        }
    }

    It 'requires quarantine readback after an acknowledged write (<Scenario>)' -ForEach @(
        @{ Scenario = 'unchanged with warnings'; ReadFails = $false; ReturnSetting = $false; UsePsws = $false }
        @{ Scenario = 'unchanged with warnings and PassThru'; ReadFails = $false; ReturnSetting = $true; UsePsws = $true }
        @{ Scenario = 'readback fails'; ReadFails = $true; ReturnSetting = $false; UsePsws = $false }
    ) {
        InModuleScope PurviewInternals -Parameters @{ ReadFails = $ReadFails; ReturnSetting = $ReturnSetting; UsePsws = $UsePsws } {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                Mock Start-Sleep {}
                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
                Mock Get-PurviewPortalRequestHeader { @{} }
                $script:quarantineUsePsws = $UsePsws
                Mock Invoke-PurviewRegisteredRoute {
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            SpoQuarantineFileSettings = [pscustomobject]@{
                                SpoQuarantineLocation = 'https://example.test/quarantine'
                                SpoQuarantineText = 'Original message'
                            }
                            WhenChangedUTC = '2026-01-02T03:04:05.1200000Z'
                            EndpointDlpGlobalSettingsPsws = @('{"Setting":"DailyBandwidthLimitInMB","Value":"250"}')
                            SiteGroupsPsws = if (-not $script:quarantineUsePsws) { ,@('{"Name":"Synthetic site group"}') }
                            DlpAppGroupsPsws = if ($script:quarantineUsePsws) { ,@('{"Name":"Preferred apps","Apps":[]}') }
                            DlpAppGroups = '[{"Name":"Singleton apps","Apps":[{"Name":"Editor","ExecutableName":"editor.exe","Quarantine":true,"FfeEnabled":false}]},{"Name":"Empty apps","Apps":[]},{"Name":"Multiple apps","Apps":[{"Name":"First","ExecutableName":"first.exe"},{"Name":"Second","ExecutableName":"second.exe"}]}]'
                            DlpPrinterGroupsPsws = if ($script:quarantineUsePsws) { ,@('{"groupName":"Preferred printers","printers":["Preferred"]}') }
                            DlpPrinterGroups = '{"groups":[{"groupName":"Synthetic printers","printers":["Fixture"]}]}'
                            DlpRemovableMediaGroupsPsws = $null
                            DlpRemovableMediaGroups = '{"groups":[{"groupName":"Synthetic media","removableMedia":["Volume"]}]}'
                            DlpNetworkShareGroupsPsws = $null
                            DlpNetworkShareGroups = '{"groups":[{"groupName":"Synthetic shares","networkShares":["Fixture share"]}]}'
                            DlpExtensionGroupsPsws = $null
                            DlpExtensionGroups = '{"groups":[{"groupName":"Synthetic extensions","extensions":[".fixture"]}]}'
                        })
                    }
                }
                if ($ReadFails) {
                    Mock Invoke-PurviewRegisteredRoute { throw 'synthetic-private-read-error' } -ParameterFilter { $script:quarantinePostSent }
                }
                $script:quarantinePostSent = $false
                Mock Invoke-WebRequest {
                    $script:quarantinePostSent = $true
                    $script:quarantineWireBody = $Body
                    [pscustomobject]@{
                        StatusCode = 200
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"value":[],"@odata.warnings":["synthetic-private-warning"]}'
                    }
                } -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/*/InvokeCommand' }

                $failure = {
                    Set-PurviewDlpFileQuarantineSetting -Location 'https://example.test/quarantine' -Message 'Updated message' -TenantId 'tenant-test' -Confirm:$false -PassThru:$ReturnSetting
                } | Should -Throw -ErrorId 'PurviewFileQuarantineWriteUnconfirmed' -PassThru

                $failure.Exception.Message | Should -Not -Match 'synthetic-private'
                $command = ($script:quarantineWireBody | ConvertFrom-Json -DateKind String).CmdletInput
                $command.CmdletName | Should -BeExactly 'Set-PolicyConfig'
                $wire = $command.Parameters
                $wire.PSObject.Properties.Name | Sort-Object | Should -Be @(
                    'ConcurrencyToken', 'DlpAppGroupsPsws', 'DlpExtensionGroups', 'DlpNetworkShareGroups',
                    'DlpPrinterGroups', 'DlpRemovableMediaGroups', 'EndpointDlpGlobalSettingsPsws', 'SiteGroupsPsws',
                    'SpoQuarantineLocation', 'SpoQuarantineText'
                )
                $wire.ConcurrencyToken | Should -BeExactly '2026-01-02T03:04:05.1200000Z'
                $wire.SpoQuarantineLocation | Should -BeExactly 'https://example.test/quarantine'
                $wire.SpoQuarantineText | Should -BeExactly 'Updated message'
                $appGroups = @($wire.DlpAppGroupsPsws | ForEach-Object { $_ | ConvertFrom-Json })
                $printerGroup = ($wire.DlpPrinterGroups | ConvertFrom-Json).groups[0]
                if ($UsePsws) {
                    $appGroups | Should -HaveCount 1
                    $appGroups[0].Name | Should -BeExactly 'Preferred apps'
                    $appGroups[0].Apps | Should -BeExactly '[]'
                    $printerGroup.printers[0] | Should -BeExactly 'Preferred'
                    $wire.SiteGroupsPsws | Should -HaveCount 0
                }
                else {
                    $appGroups | Should -HaveCount 3
                    $appGroups[0].Name | Should -BeExactly 'Singleton apps'
                    $singleApp = ConvertFrom-Json -InputObject $appGroups[0].Apps -NoEnumerate
                    ,$singleApp | Should -BeOfType ([array])
                    $singleApp | Should -HaveCount 1
                    $singleApp[0].Name | Should -BeExactly 'Editor'
                    $singleApp[0].ExecutableName | Should -BeExactly 'editor.exe'
                    $singleApp[0].Quarantine | Should -BeTrue
                    $singleApp[0].FfeEnabled | Should -BeFalse
                    $appGroups[1].Apps | Should -BeExactly '[]'
                    ($appGroups[2].Apps | ConvertFrom-Json).ExecutableName | Should -Be @('first.exe', 'second.exe')
                    $printerGroup.printers[0] | Should -BeExactly 'Fixture'
                    $wire.SiteGroupsPsws | Should -HaveCount 1
                    ($wire.SiteGroupsPsws[0] | ConvertFrom-Json).Name | Should -BeExactly 'Synthetic site group'
                }
                ($wire.DlpRemovableMediaGroups | ConvertFrom-Json).groups[0].removableMedia[0] | Should -BeExactly 'Volume'
                ($wire.DlpNetworkShareGroups | ConvertFrom-Json).groups[0].networkShares[0] | Should -BeExactly 'Fixture share'
                ($wire.DlpExtensionGroups | ConvertFrom-Json).groups[0].extensions[0] | Should -BeExactly '.fixture'
                $wire.EndpointDlpGlobalSettingsPsws | Should -HaveCount 1
                ($wire.EndpointDlpGlobalSettingsPsws[0] | ConvertFrom-Json).Value | Should -BeExactly '250'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'Post' }
                Should -Invoke Invoke-PurviewRegisteredRoute -Times 6 -Exactly -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }
        }
    }

    It 'does not dispatch a file quarantine write without a fresh token' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'FileQuarantine' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        SiteGroupsPsws = @()
                        EndpointDlpGlobalSettingsPsws = @()
                    })
                }
            }
            Mock Invoke-PurviewAdminApiCommand { throw 'Unexpected write.' }

            {
                Set-PurviewDlpFileQuarantineSetting -Location 'https://example.test/quarantine' -Confirm:$false
            } | Should -Throw '*concurrency token required*'

            Should -Invoke Invoke-PurviewAdminApiCommand -Times 0 -Exactly
        }
    }

    It 'enables endpoint just-in-time protection through New-JitConfiguration' {
        InModuleScope PurviewInternals {
            $script:lastJitMutation = $null

            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = $null
                    Identity                  = $null
                    Status                    = 'NotConfigured'
                    Mode                      = $null
                    Enabled                   = $false
                    FallbackAction            = $null
                    CustomNotificationEnabled = $null
                    EndpointScope             = @()
                    EndpointScopeDisplayName  = @()
                }
            } -ParameterFilter { $null -eq $script:lastJitMutation }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastJitMutation = [pscustomobject]@{
                    CmdletName       = $CmdletName
                    Parameters       = $Parameters
                    AdditionalHeaders = $AdditionalHeaders
                }
            }
            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'Enabled'
                    Mode                      = 'Enable'
                    Enabled                   = $true
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            } -ParameterFilter { $null -ne $script:lastJitMutation }

            $result = Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $script:lastJitMutation.CmdletName | Should -Be 'New-JitConfiguration'
            $script:lastJitMutation.Parameters.Name | Should -Be 'Jit'
            $script:lastJitMutation.Parameters.Mode | Should -Be 'Enable'
            $script:lastJitMutation.Parameters.EndpointDlpLocation | Should -Be @('All')
            ($script:lastJitMutation.Parameters.EndpointConfig | ConvertFrom-Json -Depth 25).JitFallbackAction | Should -Be 'Allow'
            $script:lastJitMutation.AdditionalHeaders['x-servicetype'] | Should -Be 'Ucc'
        }
    }

    It 'disables endpoint just-in-time protection through Set-JitConfiguration' {
        InModuleScope PurviewInternals {
            $script:lastJitDisableMutation = $null

            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'Enabled'
                    Mode                      = 'Enable'
                    Enabled                   = $true
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            } -ParameterFilter { $null -eq $script:lastJitDisableMutation }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastJitDisableMutation = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }
            }
            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'PendingDeletion'
                    Mode                      = 'PendingDeletion'
                    Enabled                   = $false
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            } -ParameterFilter { $null -ne $script:lastJitDisableMutation }

            $result = Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $false -PassThru -Confirm:$false

            $result.Status | Should -Be 'PendingDeletion'
            $script:lastJitDisableMutation.CmdletName | Should -Be 'Set-JitConfiguration'
            $script:lastJitDisableMutation.Parameters.Identity | Should -Be 'Jit'
            $script:lastJitDisableMutation.Parameters.Mode | Should -Be 'Disable'
        }
    }

    It 'blocks re-enabling endpoint just-in-time protection while the backend record is pending deletion' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'PendingDeletion'
                    Mode                      = 'PendingDeletion'
                    Enabled                   = $false
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            }

            { Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -Confirm:$false } | Should -Throw 'Endpoint DLP just-in-time protection is currently pending deletion. Wait for backend cleanup to finish before enabling it again.'
        }
    }

    It 'removes endpoint just-in-time protection through Remove-JitConfiguration' {
        InModuleScope PurviewInternals {
            $script:lastJitRemoveMutation = $null

            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'Enabled'
                    Mode                      = 'Enable'
                    Enabled                   = $true
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            } -ParameterFilter { $null -eq $script:lastJitRemoveMutation }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastJitRemoveMutation = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }
            }
            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Name                      = 'Jit'
                    Identity                  = 'Jit'
                    Status                    = 'PendingDeletion'
                    Mode                      = 'PendingDeletion'
                    Enabled                   = $false
                    FallbackAction            = 'Allow'
                    CustomNotificationEnabled = $false
                    EndpointScope             = @('All')
                    EndpointScopeDisplayName  = @('All')
                }
            } -ParameterFilter { $null -ne $script:lastJitRemoveMutation }

            $result = Remove-PurviewEndpointDlpJustInTimeProtectionSetting -PassThru -Confirm:$false

            $result.Status | Should -Be 'PendingDeletion'
            $script:lastJitRemoveMutation.CmdletName | Should -Be 'Remove-JitConfiguration'
            $script:lastJitRemoveMutation.Parameters.Identity | Should -Be 'Jit'
        }
    }

    It 'filters Mac endpoint path exclusions with case-sensitive matching' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    DefaultPathExclusionsEnabled    = $true
                    MacDefaultPathExclusionsEnabled = $true
                    SettingsByName                  = [ordered]@{
                        MacPathExclusion = @(
                            [pscustomobject]@{
                                Setting = 'MacPathExclusion'
                                Value   = '/opt/Test'
                                Raw     = [pscustomobject]@{
                                    Setting = 'MacPathExclusion'
                                    Value   = '/opt/Test'
                                }
                            }
                        )
                    }
                }
            }

            @(Get-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/opt/test').Count | Should -Be 0
            (Get-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/opt/Test').Path | Should -Be '/opt/Test'
        }
    }

    It 'returns the endpoint default path exclusion setting with platform metadata' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    DefaultPathExclusionsEnabled    = $true
                    MacDefaultPathExclusionsEnabled = $false
                    SettingsByName                  = [ordered]@{
                        DefaultPathExclusionsEnabled = @(
                            [pscustomobject]@{
                                Setting = 'DefaultPathExclusionsEnabled'
                                Value   = $true
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows

            $result.Platform | Should -Be 'Windows'
            $result.Enabled | Should -BeTrue
            $result.Description | Should -Be 'Recommended path exclusions are included for Windows endpoint DLP.'
        }
    }

    It 'returns the endpoint evidence collection setting with normalized values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    EvidenceCollectionEnabled = $true
                    EvidenceRetentionInDays   = 60
                    EvidenceStoreType         = 'CustomerManaged'
                    EvidenceStorageAccounts   = @(
                        [pscustomobject]@{
                            Name    = 'DLP'
                            BlobUri = 'https://getsecurersharedsvcsdia.file.core.windows.net/dlp'
                        }
                    )
                    SettingsByName            = @{
                        EvidenceStoreSettings = @(
                            [pscustomobject]@{
                                Setting = 'EvidenceStoreSettings'
                                Value   = [pscustomobject]@{
                                    FileEvidenceIsEnabled = $true
                                    NumberOfDaysToRetain  = 60
                                    Store                 = 'CustomerManaged'
                                    StorageAccounts       = @(
                                        [pscustomobject]@{
                                            Name    = 'DLP'
                                            BlobUri = 'https://getsecurersharedsvcsdia.file.core.windows.net/dlp'
                                        }
                                    )
                                }
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpEvidenceCollectionSetting
            $result.Enabled | Should -BeTrue
            $result.RetentionDays | Should -Be 60
            $result.StoreType | Should -Be 'CustomerManaged'
            $result.StorageAccounts[0].Name | Should -Be 'DLP'
            $result.Description | Should -Be 'File evidence collection is enabled for endpoint DLP.'
        }
    }

    It 'returns the endpoint network share coverage setting with admin-friendly text' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    NetworkPathEnforcementEnabled = $true
                    SettingsByName                = @{
                        NetworkPathEnforcementEnabled = @(
                            [pscustomobject]@{
                                Setting = 'NetworkPathEnforcementEnabled'
                                Value   = $true
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpNetworkShareCoverageSetting
            $result.Enabled | Should -BeTrue
            $result.Description | Should -Be 'Endpoint DLP coverage for network shares and mapped network drives is enabled.'
        }
    }

    It 'returns the endpoint business justification setting with admin-friendly mode names' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    BusinessJustificationModeId = 2
                    BusinessJustificationMode   = 'OnlyShowDefaultOptions'
                    SettingsByName              = @{
                        CustomBusinessJustificationNotification = @(
                            [pscustomobject]@{
                                Setting = 'CustomBusinessJustificationNotification'
                                Value   = 2
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpBusinessJustificationSetting
            $result.Mode | Should -Be 'OnlyShowDefaultOptions'
            $result.ModeId | Should -Be 2
            $result.Description | Should -Be 'Only show default options'
        }
    }

    It 'returns the endpoint onboarded server setting with admin-friendly text' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    OnboardedServerSupportEnabled = $true
                    SettingsByName                = @{
                        serverDlpEnabled = @(
                            [pscustomobject]@{
                                Setting = 'serverDlpEnabled'
                                Value   = $true
                            }
                        )
                    }
                }
            }

            $result = Get-PurviewEndpointDlpOnboardedServerSetting
            $result.Enabled | Should -BeTrue
            $result.Description | Should -Be 'Endpoint DLP is enabled for all servers that are onboarded in your organization.'
        }
    }

    It 'returns endpoint application groups with normalized application records' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @(
                                '{"Description":"","Id":"app-group-1","Name":"Cloud Storage","Apps":"[{\"ExecutableName\":\"dropbox.exe\",\"FfeEnabled\":false,\"Name\":\"Dropbox\",\"Quarantine\":true},{\"ExecutableName\":\"box.exe\",\"FfeEnabled\":true,\"Name\":\"Box\",\"Quarantine\":false}]"}'
                            )
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpPrinterGroupsPsws         = @()
                            DlpRemovableMediaGroupsPsws  = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }

            $result = Get-PurviewEndpointDlpApplicationGroup -ApplicationName 'Drop*' -QuarantinedOnly
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Cloud Storage'
            $result[0].ApplicationCount | Should -Be 1
            $result[0].Applications[0].Name | Should -Be 'Dropbox'
            $result[0].Applications[0].ExecutableName | Should -Be 'dropbox.exe'
            $result[0].Applications[0].Quarantine | Should -BeTrue
            $result[0].Applications[0].FastFileEnumerationEnabled | Should -BeFalse
        }
    }

    It 'returns endpoint cloud service domains with the active restriction mode' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    CloudAppMode            = 'Block'
                    CloudAppRestrictionList = @('dlptest.com', 'contoso.sharepoint.com')
                }
            }

            $result = Get-PurviewEndpointDlpCloudServiceDomain -Domain '*sharepoint*'
            $result | Should -HaveCount 1
            $result[0].ServiceDomain | Should -Be 'contoso.sharepoint.com'
            $result[0].RestrictionMode | Should -Be 'Block'
        }
    }

    It 'returns endpoint unallowed applications with filtering' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    UnallowedApps = @(
                        [pscustomobject]@{
                            Name       = 'Atom'
                            Executable = 'atom.bat'
                            Raw        = [pscustomobject]@{ Name = 'Atom' }
                        },
                        [pscustomobject]@{
                            Name       = 'Notepad++'
                            Executable = 'notepad++.exe'
                            Raw        = [pscustomobject]@{ Name = 'Notepad++' }
                        }
                    )
                }
            }

            $result = Get-PurviewEndpointDlpUnallowedApplication -Executable 'notepad*'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Notepad++'
            $result[0].Executable | Should -Be 'notepad++.exe'
        }
    }

    It 'returns endpoint unallowed browsers with filtering' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewEndpointDlpSetting {
                [pscustomobject]@{
                    UnallowedBrowsers = @(
                        [pscustomobject]@{
                            Name       = 'Firefox'
                            Executable = 'firefox.exe'
                            Raw        = [pscustomobject]@{ Name = 'Firefox' }
                        },
                        [pscustomobject]@{
                            Name       = 'Chrome'
                            Executable = 'chrome.exe'
                            Raw        = [pscustomobject]@{ Name = 'Chrome' }
                        }
                    )
                }
            }

            $result = Get-PurviewEndpointDlpUnallowedBrowser -Name 'Fire*'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Firefox'
            $result[0].Executable | Should -Be 'firefox.exe'
        }
    }

    It 'updates endpoint application groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @(
                                '{"Id":"group-1","Name":"Text Editors","Description":"","Apps":"[{\"ExecutableName\":\"notepad++.exe\",\"FfeEnabled\":false,\"Name\":\"Notepad++\",\"Quarantine\":false}]"}'
                            )
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @()
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpApplicationGroup {
                [pscustomobject]@{
                    Name             = 'Copilot App Group'
                    Description      = ''
                    ApplicationCount = 1
                    Applications     = @(
                        [pscustomobject]@{
                            Name                       = 'Copilot Group App'
                            ExecutableName             = 'copilotgroupapp.exe'
                            FastFileEnumerationEnabled = $false
                            Quarantine                 = $false
                        }
                    )
                }
            }

            $result = Set-PurviewEndpointDlpApplicationGroup -Name 'Copilot App Group' -Application @(
                @{ Name = 'Copilot Group App'; ExecutableName = 'copilotgroupapp.exe' }
            ) -PassThru -Confirm:$false

            $result.Name | Should -Be 'Copilot App Group'
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedGroups = @($script:lastEndpointDlpMutation.DlpAppGroupsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $mutatedGroups | Should -HaveCount 2
            ($mutatedGroups | Where-Object { $_.Name -eq 'Copilot App Group' }).Description | Should -Be ''
            $addedGroup = @($mutatedGroups | Where-Object { $_.Name -eq 'Copilot App Group' })[0]
            $addedApps = @($addedGroup.Apps | ConvertFrom-Json -Depth 25)
            $addedApps | Should -HaveCount 1
            $addedApps[0].Name | Should -Be 'Copilot Group App'
            $addedApps[0].ExecutableName | Should -Be 'copilotgroupapp.exe'
            $addedApps[0].Quarantine | Should -BeFalse
            $addedApps[0].FfeEnabled | Should -BeFalse
        }
    }

    It 'updates endpoint business justification settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"1","Setting":"CustomBusinessJustificationNotification"}',
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpBusinessJustificationSetting {
                [pscustomobject]@{
                    Mode        = 'OnlyShowCustomTextBox'
                    ModeId      = 3
                    Description = 'Only show custom text box'
                }
            }

            $result = Set-PurviewEndpointDlpBusinessJustificationSetting -Mode OnlyShowCustomTextBox -PassThru -Confirm:$false

            $result.Mode | Should -Be 'OnlyShowCustomTextBox'
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSetting = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 } | Where-Object { $_.Setting -eq 'CustomBusinessJustificationNotification' })[0]
            $updatedSetting.Value | Should -Be '3'
        }
    }

    It 'updates endpoint audit file activity settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"false","Setting":"AuditFileActivity"}',
                                '{"Value":"1","Setting":"CustomBusinessJustificationNotification"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpAuditFileActivitySetting {
                [pscustomobject]@{
                    Enabled     = $true
                    Description = 'File activity is always audited for onboarded devices, regardless of whether they are included in an active policy.'
                }
            }

            $result = Set-PurviewEndpointDlpAuditFileActivitySetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSetting = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 } | Where-Object { $_.Setting -eq 'AuditFileActivity' })[0]
            $updatedSetting.Value | Should -Be 'true'
        }
    }

    It 'updates endpoint evidence collection settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":{"FileEvidenceIsEnabled":true,"NumberOfDaysToRetain":60,"StorageAccounts":[{"Name":"DLP","BlobUri":"https://getsecurersharedsvcsdia.file.core.windows.net/dlp"}],"Store":"CustomerManaged"},"Setting":"EvidenceStoreSettings"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpEvidenceCollectionSetting {
                [pscustomobject]@{
                    Enabled = $false
                }
            }

            $result = Set-PurviewEndpointDlpEvidenceCollectionSetting -Enabled $false -PassThru -Confirm:$false

            $result.Enabled | Should -BeFalse
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSetting = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 } | Where-Object { $_.Setting -eq 'EvidenceStoreSettings' })[0]
            $updatedSetting.Value.FileEvidenceIsEnabled | Should -BeFalse
            $updatedSetting.Value.NumberOfDaysToRetain | Should -Be 60
            $updatedSetting.Value.Store | Should -Be 'CustomerManaged'
        }
    }

    Context 'endpoint evidence retention' {
        BeforeEach {
            Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute { $fixture } -ModuleName PurviewInternals -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-WebRequest { throw 'Unexpected HTTP request.' } -ModuleName PurviewInternals

            $sibling = '{"Value":"true","Setting":"AuditFileActivity"}'
            $fixture = [pscustomobject]@{
                BaselineValue = '{"FileEvidenceIsEnabled":true,"NumberOfDaysToRetain":60,"Store":"CustomerManaged","StorageAccounts":[{"Name":"Fixture","BlobUri":"https://storage.example.invalid/evidence"}],"Options":{"Labels":["fixture","001","false","2026-03-04T05:06:07.1200+05:30"],"Enabled":false,"Limit":null}}'
                ResultData = @(
                    [pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = @($sibling)
                        SiteGroupsPsws                = @('{"Name":"Fixture site group"}')
                        WhenChangedUTC                = '2026-01-01T00:00:00Z'
                    }
                )
            }
            Mock Get-PurviewPortalRequestHeader { @{} } -ModuleName PurviewInternals
            $requests = [System.Collections.Generic.List[string]]::new()
            Mock Invoke-WebRequest {
                $requests.Add($Body)
                [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = '{}' }
            } -ModuleName PurviewInternals -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/InvokeCommand' }

            InModuleScope PurviewInternals {
                $script:previousSession = $script:purviewPortalSession
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            }
        }

        AfterEach {
            InModuleScope PurviewInternals {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $script:previousSession
                Remove-Variable previousSession -Scope Script
            }
        }

        It 'accepts a singleton evidence container (<Source>)' -Tag 'MainSingleton' -ForEach @(
            @{ Source = 'PSWS string' }
            @{ Source = 'PSWS object' }
            @{ Source = 'legacy JSON object' }
        ) {
            $row = '{"Setting":"EvidenceStoreSettings","Value":' + $fixture.BaselineValue + '}'
            $record = $fixture.ResultData[0]
            $writeSingleton = {
                param([string]$WireRow)
                switch ($Source) {
                    'PSWS string' { $record.EndpointDlpGlobalSettingsPsws = $WireRow }
                    'PSWS object' { $record.EndpointDlpGlobalSettingsPsws = ConvertFrom-Json -InputObject $WireRow -DateKind String }
                    'legacy JSON object' {
                        $record.EndpointDlpGlobalSettingsPsws = @()
                        $record | Add-Member -NotePropertyName EndpointDlpGlobalSettings -NotePropertyValue $WireRow -Force
                    }
                }
            }
            & $writeSingleton $row

            (Get-PurviewEndpointDlpSetting).EvidenceRetentionInDays | Should -Be 60
            (Get-PurviewEndpointDlpEvidenceCollectionSetting).RetentionDays | Should -Be 60
            { Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/tmp/fixture' -Confirm:$false } |
                Should -Throw -ExpectedMessage '*readable endpoint DLP settings list*'
            (Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 60 -TenantId '11111111-1111-1111-1111-111111111111' -Confirm:$false -PassThru).RetentionDays |
                Should -Be 60
            $requests.Count | Should -Be 0

            Mock Invoke-PurviewRegisteredRoute {
                if ($requests.Count) {
                    $persisted = ($requests[0] | ConvertFrom-Json -DateKind String).CmdletInput.Parameters.EndpointDlpGlobalSettingsPsws[0]
                    & $writeSingleton $persisted
                }
                $fixture
            } -ModuleName PurviewInternals -ParameterFilter { $Name -eq 'GetDlpSetting' }

            (Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -TenantId '11111111-1111-1111-1111-111111111111' -Confirm:$false -PassThru).RetentionDays |
                Should -Be 30

            $requests.Count | Should -Be 1
            $command = (ConvertFrom-Json -InputObject $requests[0] -DateKind String).CmdletInput
            $command.CmdletName | Should -BeExactly 'Set-PolicyConfig'
            $rows = $command.Parameters.EndpointDlpGlobalSettingsPsws
            $rows | Should -HaveCount 1
            $rows[0] | Should -BeExactly $row.Replace('"NumberOfDaysToRetain":60', '"NumberOfDaysToRetain":30')
        }

        It 'rejects ambiguous endpoint evidence rows before HTTP dispatch (<Shape>)' -ForEach @(
            @{ Shape = 'PSWS singleton array'; PswsRow = '[{"Setting":"EvidenceStoreSettings","Value":{}}]' }
            @{ Shape = 'PSWS sibling array'; PswsRow = '[{"Setting":"Other","Value":true}]' }
            @{ Shape = 'PSWS expanded array'; PswsRow = '[{},{}]' }
            @{ Shape = 'legacy encoded object'; Legacy = '["{\"Setting\":\"Other\"}"]' }
            @{ Shape = 'legacy number'; Legacy = '[7]' }
            @{ Shape = 'legacy nested array'; Legacy = '[[{"Setting":"Other"}]]' }
        ) {
            $record = $fixture.ResultData[0]
            if ($PswsRow) {
                $record.EndpointDlpGlobalSettingsPsws += $PswsRow
            }
            else {
                $record.EndpointDlpGlobalSettingsPsws = @()
                $record | Add-Member -NotePropertyName EndpointDlpGlobalSettings -NotePropertyValue $Legacy
            }

            { Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -TenantId '11111111-1111-1111-1111-111111111111' -Confirm:$false } |
                Should -Throw '*endpoint DLP settings*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 0 -Scope It
        }

        It 'preserves sibling rows and typed strings in the retention HTTP payload (<Shape>, <Source>)' -ForEach @(
            @{ Shape = 'JSON string'; Source = 'PSWS' }
            @{ Shape = 'structured object'; Source = 'PSWS' }
            @{ Shape = 'structured object'; Source = 'legacy JSON' }
        ) {
            $value = if ($Shape -eq 'JSON string') { ConvertTo-Json -InputObject $fixture.BaselineValue -Compress } else { $fixture.BaselineValue }
            $jsonSibling = '{"Setting":"OtherSetting","Value":"{\"Enabled\":true,\"Items\":[\"001\"]}","Extra":false}'
            $row = '{"Value":' + $value + ',"Setting":"EvidenceStoreSettings","Executable":"fixture"}'
            $record = $fixture.ResultData[0]
            if ($Source -eq 'legacy JSON') {
                $record.EndpointDlpGlobalSettingsPsws = @()
                $record | Add-Member -NotePropertyName EndpointDlpGlobalSettings -NotePropertyValue ('[' + ($sibling, $row, $jsonSibling -join ',') + ']')
            }
            else {
                # Preserve even the formatting of a PSWS row outside the edit.
                $jsonSibling = '  ' + $jsonSibling
                $record.EndpointDlpGlobalSettingsPsws += @($row, $jsonSibling)
            }

            Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -TenantId '11111111-1111-1111-1111-111111111111' -Confirm:$false

            $requests.Count | Should -Be 1
            $command = (ConvertFrom-Json -InputObject $requests[0] -DateKind String -AsHashtable).CmdletInput
            $command.CmdletName | Should -BeExactly 'Set-PolicyConfig'
            $rows = $command.Parameters.EndpointDlpGlobalSettingsPsws
            $evidence = ConvertFrom-Json -InputObject $rows[1] -DateKind String
            $evidence.Value.Options.Labels[3] | Should -BeExactly '2026-03-04T05:06:07.1200+05:30'
            $rows[2] | Should -BeExactly $jsonSibling
            $expectedValue = $fixture.BaselineValue.Replace('"NumberOfDaysToRetain":60', '"NumberOfDaysToRetain":30')
            $expected = @{
                EndpointDlpGlobalSettingsPsws = @($sibling, ('{"Value":' + $expectedValue + ',"Setting":"EvidenceStoreSettings","Executable":"fixture"}'), $jsonSibling)
                SiteGroupsPsws                = @('{"Name":"Fixture site group"}')
                DlpAppGroupsPsws              = @()
                DlpPrinterGroups              = '{"groups":[]}'
                DlpRemovableMediaGroups       = '{"groups":[]}'
                DlpNetworkShareGroups         = '{"groups":[]}'
                DlpExtensionGroups            = '{"groups":[]}'
                ConcurrencyToken              = '2026-01-01T00:00:00Z'
            }
            $command.Parameters.Count | Should -Be $expected.Count
            foreach ($key in $expected.Keys) {
                ConvertTo-Json -InputObject $command.Parameters[$key] -Compress | Should -BeExactly (ConvertTo-Json -InputObject $expected[$key] -Compress)
            }
        }

        It 'preserves retention and storage when only disabling evidence in a JSON string' {
            $encoded = ConvertTo-Json -InputObject $fixture.BaselineValue -Compress
            $fixture.ResultData[0].EndpointDlpGlobalSettingsPsws += '{"Value":' + $encoded + ',"Setting":"EvidenceStoreSettings"}'
            Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

            Set-PurviewEndpointDlpEvidenceCollectionSetting -Enabled $false -Confirm:$false

            $expectedValue = $fixture.BaselineValue.Replace('"FileEvidenceIsEnabled":true', '"FileEvidenceIsEnabled":false')
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -Scope It -ParameterFilter {
                $Parameters.EndpointDlpGlobalSettingsPsws[1] -ceq ('{"Value":' + $expectedValue + ',"Setting":"EvidenceStoreSettings"}')
            }
        }

        It 'rejects duplicate evidence records without dispatch' {
            $fixture.ResultData[0].EndpointDlpGlobalSettingsPsws += @('{"Value":{},"Setting":"EvidenceStoreSettings"}') * 2
            Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals

            { Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -Confirm:$false } | Should -Throw '*multiple EvidenceStoreSettings*'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0 -Scope It
        }

        It 'does not dispatch a write for unchanged retention (<Shape>)' -ForEach @(
            @{ Shape = 'JSON string' }
            @{ Shape = 'structured object' }
        ) {
            $value = if ($Shape -eq 'JSON string') { ConvertTo-Json -InputObject $fixture.BaselineValue -Compress } else { $fixture.BaselineValue }
            $fixture.ResultData[0].EndpointDlpGlobalSettingsPsws += '{"Value":' + $value + ',"Setting":"EvidenceStoreSettings"}'

            Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals
            $result = Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 60 -PassThru -Confirm:$false

            $result.RetentionDays | Should -Be 60
            $result.StoreType | Should -Be 'CustomerManaged'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0 -Scope It
        }

        It 'rejects a malformed present evidence baseline (<Shape>) before writing' -ForEach @(
            @{ Shape = 'invalid JSON'; ValueField = '"Value":"{broken",' }
            @{ Shape = 'JSON array with one object'; ValueField = '"Value":"[{}]",' }
            @{ Shape = 'structured array with one object'; ValueField = '"Value":[{}],' }
            @{ Shape = 'scalar'; ValueField = '"Value":true,' }
            @{ Shape = 'null'; ValueField = '"Value":null,' }
            @{ Shape = 'missing value'; ValueField = '' }
        ) {
            $fixture.ResultData[0].EndpointDlpGlobalSettingsPsws += '{' + $ValueField + '"Setting":"EvidenceStoreSettings"}'

            Mock Invoke-PurviewAdminApiCommand {} -ModuleName PurviewInternals
            { Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -Confirm:$false } | Should -Throw '*EvidenceStoreSettings*'
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0 -Scope It
        }
    }

    It 'updates endpoint network share coverage settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"false","Setting":"NetworkPathEnforcementEnabled"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpNetworkShareCoverageSetting {
                [pscustomobject]@{
                    Enabled = $true
                }
            }

            $result = Set-PurviewEndpointDlpNetworkShareCoverageSetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSetting = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 } | Where-Object { $_.Setting -eq 'NetworkPathEnforcementEnabled' })[0]
            $updatedSetting.Value | Should -Be 'true'
        }
    }

    It 'updates endpoint advanced classification settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}',
                                '{"Value":"true","Setting":"BandwidthLimitEnabled"}',
                                '{"Value":"1000","Setting":"DailyBandwidthLimitInMB"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpAdvancedClassificationSetting {
                [pscustomobject]@{
                    Enabled                 = $true
                    BandwidthLimitEnabled   = $false
                    DailyBandwidthLimitInMb = 0
                }
            }

            $result = Set-PurviewEndpointDlpAdvancedClassificationSetting -BandwidthLimitEnabled $false -PassThru -Confirm:$false

            $result.BandwidthLimitEnabled | Should -BeFalse
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            (@($updatedSettings | Where-Object { $_.Setting -eq 'AdvancedClassificationEnabled' })[0].Value) | Should -Be 'true'
            (@($updatedSettings | Where-Object { $_.Setting -eq 'BandwidthLimitEnabled' })[0].Value) | Should -Be 'false'
            (@($updatedSettings | Where-Object { $_.Setting -eq 'DailyBandwidthLimitInMB' })[0].Value) | Should -Be '0'
        }
    }

    It 'updates endpoint onboarded server settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"false","Setting":"serverDlpEnabled"}',
                                '{"Value":"true","Setting":"AuditFileActivity"}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpOnboardedServerSetting {
                [pscustomobject]@{
                    Enabled     = $true
                    Description = 'Endpoint DLP is enabled for all servers that are onboarded in your organization.'
                }
            }

            $result = Set-PurviewEndpointDlpOnboardedServerSetting -Enabled $true -PassThru -Confirm:$false

            $result.Enabled | Should -BeTrue
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $updatedSetting = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 } | Where-Object { $_.Setting -eq 'serverDlpEnabled' })[0]
            $updatedSetting.Value | Should -Be 'true'
        }
    }

    It 'removes endpoint application groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @(
                                '{"Id":"group-1","Name":"Text Editors","Description":"","Apps":"[{\"ExecutableName\":\"notepad++.exe\",\"FfeEnabled\":false,\"Name\":\"Notepad++\",\"Quarantine\":false}]"}',
                                '{"Name":"Copilot App Group","Description":"","Apps":"[{\"ExecutableName\":\"copilotgroupapp.exe\",\"FfeEnabled\":false,\"Name\":\"Copilot Group App\",\"Quarantine\":false}]"}'
                            )
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @()
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Remove-PurviewEndpointDlpApplicationGroup -Name 'Copilot App Group' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedGroups = @($script:lastEndpointDlpMutation.DlpAppGroupsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $mutatedGroups | Should -HaveCount 1
            $mutatedGroups[0].Name | Should -Be 'Text Editors'
        }
    }

    It 'updates endpoint cloud service domains through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"Block","Setting":"CloudAppMode"}',
                                '{"Value":"dlptest.com","Setting":"CloudAppRestrictionList"}',
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Get-PurviewEndpointDlpCloudServiceDomain {
                @(
                    [pscustomobject]@{ ServiceDomain = 'dlptest.com'; RestrictionMode = 'Block' },
                    [pscustomobject]@{ ServiceDomain = 'copilot-temp-domain.example.com'; RestrictionMode = 'Block' }
                )
            }

            $result = Set-PurviewEndpointDlpCloudServiceDomain -Domain 'copilot-temp-domain.example.com' -PassThru -Confirm:$false

            $result | Should -HaveCount 2
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppMode' }).Count | Should -Be 1
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppMode' })[0].Value | Should -Be 'Block'
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppRestrictionList' } | ForEach-Object { $_.Value }) | Should -Be @('dlptest.com', 'copilot-temp-domain.example.com')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' }).Count | Should -Be 1
        }
    }

    It 'removes endpoint cloud service domains through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"Block","Setting":"CloudAppMode"}',
                                '{"Value":"dlptest.com","Setting":"CloudAppRestrictionList"}',
                                '{"Value":"copilot-temp-domain.example.com","Setting":"CloudAppRestrictionList"}',
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Remove-PurviewEndpointDlpCloudServiceDomain -Domain 'copilot-temp-domain*' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppRestrictionList' } | ForEach-Object { $_.Value }) | Should -Be @('dlptest.com')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppMode' }).Count | Should -Be 1
            @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' }).Count | Should -Be 1
        }
    }

    It 'updates Windows endpoint path exclusions through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                if ($script:lastEndpointDlpMutation) {
                    return [pscustomobject]@{ ResultData = @([pscustomobject]$script:lastEndpointDlpMutation) }
                }
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettings     = '[{"Value":"C:\\Fallback","Setting":"PathExclusion"}]'
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"C:\\Test","Setting":"PathExclusion"}',
                                '{"Value":"true","Setting":"DefaultPathExclusionsEnabled"}',
                                '{"Value":"Block","Setting":"CloudAppMode"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            $result = Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\CopilotTempPathExclude' -PassThru -Confirm:$false

            $result | Should -HaveCount 2
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'PathExclusion' } | ForEach-Object { $_.Value }) | Should -Be @('C:\Test', 'C:\CopilotTempPathExclude')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'DefaultPathExclusionsEnabled' }).Count | Should -Be 1
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppMode' }).Count | Should -Be 1
        }
    }

    It 'uses the fresh PolicyConfig wire timestamp verbatim in a Windows path mutation' {
        InModuleScope PurviewInternals {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                Mock Test-PurviewConnectionRefreshRequired { $false }
                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                $script:pathMutationWire = $null
                Mock Invoke-WebRequest {
                    if ($script:pathMutationWire) {
                        $parameters = ($script:pathMutationWire | ConvertFrom-Json -DateKind String).CmdletInput.Parameters
                        return [pscustomobject]@{
                            Headers = @{ 'Content-Type' = 'application/json' }
                            Content = @{ ResultData = @($parameters) } | ConvertTo-Json -Depth 8 -Compress
                        }
                    }
                    [pscustomobject]@{
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"ResultData":[{"WhenChangedUTC":"2026-01-02T03:04:05.1200000Z","SiteGroupsPsws":[],"EndpointDlpGlobalSettingsPsws":[]},{"WhenChangedUTC":"2026-01-02T03:04:06Z"}]}'
                    }
                } -ParameterFilter { $Method -eq 'Get' -and $Uri -like '*/di/find/PolicyConfig*' }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Invoke-WebRequest {
                    $script:pathMutationWire = $Body
                    [pscustomobject]@{
                        StatusCode = 200
                        Headers = @{ 'Content-Type' = 'application/json' }
                        Content = '{"value":[]}'
                    }
                } -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/*/InvokeCommand' }

                $result = Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\DisposablePath' -TenantId 'tenant-test' -Confirm:$false

                $wireCommand = ($script:pathMutationWire | ConvertFrom-Json -DateKind String).CmdletInput
                $wireCommand.CmdletName | Should -BeExactly 'Set-PolicyConfig'
                $wireParameters = $wireCommand.Parameters
                $wireParameters.ConcurrencyToken | Should -BeOfType ([string])
                $wireParameters.ConcurrencyToken | Should -BeExactly '2026-01-02T03:04:05.1200000Z'
                ($wireParameters.EndpointDlpGlobalSettingsPsws[0] | ConvertFrom-Json).Value | Should -BeExactly 'C:\DisposablePath'
                $result | Should -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -ParameterFilter { $Method -eq 'Get' }
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'Post' }
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }
        }
    }

    It 'treats Windows endpoint path exclusions as case-insensitive for no-op updates' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"C:\\Test","Setting":"PathExclusion"}',
                                '{"Value":"true","Setting":"DefaultPathExclusionsEnabled"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand

            Set-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'c:\test' -Confirm:$false

            Should -Invoke Invoke-PurviewAdminApiCommand -Times 0
        }
    }

    It 'updates Mac endpoint path exclusions through Set-PolicyConfig with a JSON settings array and null PSWS settings' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                if ($script:lastEndpointDlpMutation) {
                    return [pscustomobject]@{ ResultData = @([pscustomobject]$script:lastEndpointDlpMutation) }
                }
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = $null
                            EndpointDlpGlobalSettings     = '[' + (@(
                                '{"Value":"/opt/test","Setting":"MacPathExclusion"}'
                                '{"Value":"true","Setting":"MacDefaultPathExclusionsEnabled"}'
                                '{}'
                            ) -join ',') + ']'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Set-PurviewEndpointDlpPathExclusion -Platform Mac -Path '/copilot/temp/path-exclude' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'MacPathExclusion' } | ForEach-Object { $_.Value }) | Should -Be @('/opt/test', '/copilot/temp/path-exclude')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'MacDefaultPathExclusionsEnabled' }).Value | Should -BeExactly 'true'
            @($mutatedSettings | Where-Object { @($_.PSObject.Properties).Count -eq 0 }).Count | Should -Be 1
        }
    }

    It 'removes endpoint path exclusions through Set-PolicyConfig with a JSON settings array' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                if ($script:lastEndpointDlpMutation) {
                    return [pscustomobject]@{ ResultData = @([pscustomobject]$script:lastEndpointDlpMutation) }
                }
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettings     = '[' + (@(
                                '{"Value":"C:\\Test","Setting":"PathExclusion"}'
                                '{"Value":"C:\\CopilotTempPathExclude","Setting":"PathExclusion"}'
                                '{"Value":"true","Setting":"DefaultPathExclusionsEnabled"}'
                                '{"Value":"Block","Setting":"CloudAppMode"}'
                                '{}'
                            ) -join ',') + ']'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Remove-PurviewEndpointDlpPathExclusion -Platform Windows -Path 'C:\CopilotTemp*' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'PathExclusion' } | ForEach-Object { $_.Value }) | Should -Be @('C:\Test')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'DefaultPathExclusionsEnabled' }).Count | Should -Be 1
            @($mutatedSettings | Where-Object { $_.Setting -eq 'CloudAppMode' }).Value | Should -BeExactly 'Block'
            @($mutatedSettings | Where-Object { @($_.PSObject.Properties).Count -eq 0 }).Count | Should -Be 1
        }
    }

    It 'updates endpoint default path exclusion settings through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                if ($script:lastEndpointDlpMutation) {
                    return [pscustomobject]@{ ResultData = @([pscustomobject]$script:lastEndpointDlpMutation) }
                }
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws              = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpRemovableMediaGroups       = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                            SiteGroupsPsws                = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"C:\\Test","Setting":"PathExclusion"}',
                                '{"Value":"true","Setting":"DefaultPathExclusionsEnabled"}',
                                '{"Value":"/opt/test","Setting":"MacPathExclusion"}',
                                '{"Value":"true","Setting":"MacDefaultPathExclusionsEnabled"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            $result = Set-PurviewEndpointDlpDefaultPathExclusionSetting -Platform Windows -Enabled $false -PassThru -Confirm:$false

            $result.Enabled | Should -BeFalse
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            @($mutatedSettings | Where-Object { $_.Setting -eq 'DefaultPathExclusionsEnabled' })[0].Value | Should -Be 'false'
            @($mutatedSettings | Where-Object { $_.Setting -eq 'MacDefaultPathExclusionsEnabled' })[0].Value | Should -Be 'true'
        }
    }

    It 'updates endpoint unallowed browsers through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettings     = '[' + (@(
                                '{"Value":"Firefox","Executable":"firefox.exe","Setting":"UnallowedBrowser"}'
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp"}'
                                '{}'
                            ) -join ',') + ']'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = $script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws
                    })
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $null -ne $script:lastEndpointDlpMutation }

            $result = Set-PurviewEndpointDlpUnallowedBrowser -Name 'Firefox', 'Copilot Browser' -Executable 'firefox.exe', 'copilotbrowser.exe' -PassThru -Confirm:$false

            $result | Should -HaveCount 2
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $unallowedBrowsers = @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedBrowser' })
            $unallowedBrowsers | Should -HaveCount 2
            @($unallowedBrowsers | ForEach-Object { $_.Value }) | Should -Be @('Firefox', 'Copilot Browser')
            @($unallowedBrowsers | ForEach-Object { $_.Executable }) | Should -Be @('firefox.exe', 'copilotbrowser.exe')
            $preservedApplication = @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' })
            $preservedApplication | Should -HaveCount 1
            $preservedApplication[0].Value | Should -BeExactly 'Atom'
            $preservedApplication[0].Executable | Should -BeExactly 'atom.bat'
        }
    }

    It 'removes endpoint unallowed browsers through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"Firefox","Executable":"firefox.exe","Setting":"UnallowedBrowser"}',
                                '{"Value":"Copilot Browser","Executable":"copilotbrowser.exe","Setting":"UnallowedBrowser"}',
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = $script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws
                    })
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $null -ne $script:lastEndpointDlpMutation }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Remove-PurviewEndpointDlpUnallowedBrowser -Name 'Copilot*' -Executable 'copilotbrowser.exe' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $unallowedBrowsers = @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedBrowser' })
            $unallowedBrowsers | Should -HaveCount 1
            $unallowedBrowsers[0].Value | Should -Be 'Firefox'
            $unallowedBrowsers[0].Executable | Should -Be 'firefox.exe'
            @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' }).Count | Should -Be 1
        }
    }

    It 'updates endpoint unallowed applications through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp","FfeEnabled":"false"}',
                                '{"Value":"Firefox","Executable":"firefox.exe","Setting":"UnallowedBrowser"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = $script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws
                    })
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $null -ne $script:lastEndpointDlpMutation }

            $result = Set-PurviewEndpointDlpUnallowedApplication -Name 'Atom', 'Copilot App' -Executable 'atom.bat', 'copilotapp.exe' -PassThru -Confirm:$false

            $result | Should -HaveCount 2
            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $unallowedApplications = @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' })
            $unallowedApplications | Should -HaveCount 2
            @($unallowedApplications | ForEach-Object { $_.Value }) | Should -Be @('Atom', 'Copilot App')
            @($unallowedApplications | ForEach-Object { $_.Executable }) | Should -Be @('atom.bat', 'copilotapp.exe')
            @($unallowedApplications | ForEach-Object { $_.FfeEnabled }) | Should -Be @('false', 'false')
            @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedBrowser' }).Count | Should -Be 1
        }
    }

    It 'removes endpoint unallowed applications through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            $script:lastEndpointDlpMutation = $null
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpAppGroupsPsws             = @()
                            DlpPrinterGroups             = '{"groups":[]}'
                            DlpRemovableMediaGroups      = '{"groups":[]}'
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                            SiteGroupsPsws               = @()
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"Atom","Executable":"atom.bat","Setting":"UnallowedApp","FfeEnabled":"false"}',
                                '{"Value":"Copilot App","Executable":"copilotapp.exe","Setting":"UnallowedApp","FfeEnabled":"false"}',
                                '{"Value":"Firefox","Executable":"firefox.exe","Setting":"UnallowedBrowser"}',
                                '{}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{
                        EndpointDlpGlobalSettingsPsws = $script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws
                    })
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $null -ne $script:lastEndpointDlpMutation }
            Mock Invoke-PurviewAdminApiCommand {
                $script:lastEndpointDlpMutation = $Parameters
            }

            Remove-PurviewEndpointDlpUnallowedApplication -Name 'Copilot*' -Executable 'copilotapp.exe' -Confirm:$false

            $script:lastEndpointDlpMutation | Should -Not -BeNullOrEmpty
            $mutatedSettings = @($script:lastEndpointDlpMutation.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json -Depth 25 })
            $unallowedApplications = @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedApp' })
            $unallowedApplications | Should -HaveCount 1
            $unallowedApplications[0].Value | Should -Be 'Atom'
            $unallowedApplications[0].Executable | Should -Be 'atom.bat'
            $unallowedApplications[0].FfeEnabled | Should -Be 'false'
            @($mutatedSettings | Where-Object { $_.Setting -eq 'UnallowedBrowser' }).Count | Should -Be 1
        }
    }

    It 'returns removable media groups with filtering and normalized device fields' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpRemovableMediaGroupsPsws = @(
                                '{"groupName":"Allowed USB","groupId":"group-1","removableMedia":[{"alias":"USB 1","serialNumberId":"serial-1","removableMediaPID":"pid-1"}]}',
                                '{"groupName":"Blocked USB","groupId":"group-2","removableMedia":[{"alias":"USB 2","serialNumberId":"serial-2"}]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpAppGroupsPsws              = @()
                            SiteGroupsPsws                = @()
                            DlpPrinterGroups              = '{"groups":[]}'
                            DlpNetworkShareGroups         = '{"groups":[]}'
                            DlpExtensionGroups            = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }

            $result = Get-PurviewRemovableMediaGroup -Id 'group-1'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Allowed USB'
            $result[0].DeviceCount | Should -Be 1
            $result[0].RemovableMedia[0].ProductId | Should -Be 'pid-1'
        }
    }

    It 'returns endpoint printer groups with filtering and normalized printer fields' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpPrinterGroupsPsws         = @(
                                '{"groupName":"Corp Printers","groupId":"printer-group-1","printers":[{"alias":"Finance Printer","name":"HP Finance","usbPrinter":"false"}]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpRemovableMediaGroupsPsws  = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroups           = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }

            $result = Get-PurviewEndpointDlpPrinterGroup -Id 'printer-group-1'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Corp Printers'
            $result[0].PrinterCount | Should -Be 1
            $result[0].Printers[0].FriendlyPrinterName | Should -Be 'HP Finance'
            $result[0].Printers[0].UsbPrinter | Should -BeFalse
        }
    }

    It 'returns endpoint file extension groups with filtering and normalized values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpExtensionGroupsPsws       = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad",".step"]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpPrinterGroupsPsws         = @()
                            DlpRemovableMediaGroupsPsws  = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }

            $result = Get-PurviewEndpointDlpFileExtensionGroup -Id 'ext-group-1'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Engineering Files'
            $result[0].ExtensionCount | Should -Be 2
            $result[0].Extensions | Should -Be @('cad', 'step')
        }
    }

    It 'sends an array of <DeviceCount> devices through Set-PolicyConfig' -ForEach @(
        @{ DeviceCount = 1 }
        @{ DeviceCount = 2 }
    ) {
        InModuleScope PurviewInternals -Parameters @{ DeviceCount = $DeviceCount } {
            $script:removableMediaWireBody = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpRemovableMediaGroupsPsws = @(
                                '{"groupName":"Allowed USB","groupId":"group-1","removableMedia":[{"alias":"USB 1","serialNumberId":"serial-1","primaryId":"existing-device-type"}]}'
                                '{"groupName":"Other USB","removableMedia":[{"alias":"USB 3","serialNumberId":"serial-3","primaryId":"other-device-type"}]}'
                            )
                            EndpointDlpGlobalSettings     = '[' + (@(
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}'
                                '{"Value":"{\"FileEvidenceIsEnabled\":true}","Setting":"EvidenceStoreSettings"}'
                            ) -join ',') + ']'
                            DlpAppGroupsPsws        = @('{"Name":"Apps"}')
                            SiteGroupsPsws          = @()
                            DlpPrinterGroupsPsws    = @(
                                '{"groupName":"Corp Printers","groupId":"printer-group-1","printers":[{"alias":"Finance Printer","name":"HP Finance","usbPrinter":"false"}]}'
                            )
                            DlpNetworkShareGroups   = '{"groups":[]}'
                            DlpExtensionGroupsPsws  = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad"]}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-WebRequest {
                $script:removableMediaWireBody = $Body
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[]}'
                }
            }

            $devices = @([pscustomobject]@{ Alias = 'USB 2'; SerialNumberId = 'serial-2' })
            if ($DeviceCount -eq 2) {
                $devices += [pscustomobject]@{ Alias = 'USB 1'; SerialNumberId = 'serial-1' }
            }

            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                Set-PurviewRemovableMediaGroup -Name 'Allowed USB' -RemovableMedia $devices -TenantId 'tenant-test' -Confirm:$false
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }

            Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand' -and
                $Headers['x-servicetype'] -eq 'Ucc'
            }
            $command = ($script:removableMediaWireBody | ConvertFrom-Json).CmdletInput
            $command.CmdletName | Should -BeExactly 'Set-PolicyConfig'
            $wire = $command.Parameters
            ($wire.DlpRemovableMediaGroups -is [string]) | Should -BeTrue
            $updatedGroups = $wire.DlpRemovableMediaGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 2
            $updatedGroups.groups[0].groupName | Should -Be 'Allowed USB'
            $updatedGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $media = $updatedGroups.groups[0].removableMedia
            ($media -is [array]) | Should -BeTrue
            $media | Should -HaveCount $DeviceCount
            $media[0].alias | Should -BeExactly 'USB 2'
            $media[0].serialNumberId | Should -BeExactly 'serial-2'
            $media[0].primaryId | Should -BeExactly 'RemovableMediaDevices'
            if ($DeviceCount -eq 2) {
                $media[1].alias | Should -BeExactly 'USB 1'
                $media[1].serialNumberId | Should -BeExactly 'serial-1'
                $media[1].primaryId | Should -BeExactly 'existing-device-type'
            }

            ($updatedGroups.groups[1] | ConvertTo-Json -Depth 20 -Compress) | Should -BeExactly '{"groupName":"Other USB","removableMedia":[{"alias":"USB 3","serialNumberId":"serial-3","primaryId":"other-device-type"}]}'
            $printerGroups = $wire.DlpPrinterGroups | ConvertFrom-Json -Depth 20
            $printerGroups.groups[0].groupName | Should -Be 'Corp Printers'
            $printerGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $extensionGroups = $wire.DlpExtensionGroups | ConvertFrom-Json -Depth 20
            $extensionGroups.groups[0].groupName | Should -Be 'Engineering Files'
            $extensionGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $evidenceRow = ($wire.EndpointDlpGlobalSettingsPsws | Select-Object -Last 1) | ConvertFrom-Json -Depth 20
            $evidenceRow.Value | Should -BeExactly '{"FileEvidenceIsEnabled":true}'
        }
    }

    It 'creates endpoint removable media groups with a removable-media primaryId' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpRemovableMediaGroupsPsws  = @()
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpPrinterGroupsPsws         = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                            DlpExtensionGroupsPsws       = @()
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Set-PurviewRemovableMediaGroup -Name 'New USB Group' -RemovableMedia @(
                [pscustomobject]@{
                    Alias          = 'USB 2'
                    SerialNumberId = 'serial-2'
                }
            ) -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpRemovableMediaGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'New USB Group'
            $updatedGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $updatedGroups.groups[0].removableMedia[0].serialNumberId | Should -Be 'serial-2'
            $updatedGroups.groups[0].removableMedia[0].primaryId | Should -Be 'RemovableMediaDevices'
        }
    }

    It 'keeps empty endpoint DLP group payloads empty instead of emitting null group entries' {
        InModuleScope PurviewInternals {
            $state = [pscustomobject]@{
                Record = [pscustomobject]@{
                    SiteGroupsPsws               = @()
                }
                EndpointDlpSettings = @()
                HasWritableEndpointDlpSettings = $true
                ApplicationGroups   = @()
                PrinterGroups       = @()
                RemovableMediaGroups = @()
                NetworkShareGroups  = @()
                FileExtensionGroups = @()
            }

            $parameters = Get-PurviewPolicyConfigMutationParameter -State $state
            ($parameters.DlpNetworkShareGroups | ConvertFrom-Json -Depth 20).groups | Should -Be @()
        }
    }

    It 'removes endpoint removable media groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpRemovableMediaGroupsPsws = @(
                                '{"groupName":"Allowed USB","groupId":"group-1","removableMedia":[{"alias":"USB 1","serialNumberId":"serial-1"}]}',
                                '{"groupName":"Blocked USB","groupId":"group-2","removableMedia":[{"alias":"USB 2","serialNumberId":"serial-2"}]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}'
                            )
                            DlpAppGroupsPsws        = @()
                            SiteGroupsPsws          = @()
                            DlpPrinterGroupsPsws    = @(
                                '{"groupName":"Corp Printers","groupId":"printer-group-1","printers":[{"alias":"Finance Printer","name":"HP Finance","usbPrinter":"false"}]}'
                            )
                            DlpNetworkShareGroups   = '{"groups":[]}'
                            DlpExtensionGroupsPsws  = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad"]}'
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Remove-PurviewRemovableMediaGroup -Name 'Allowed USB' -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpRemovableMediaGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'Blocked USB'
            $updatedGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $printerGroups = $script:capturedPolicyConfigParameters.DlpPrinterGroups | ConvertFrom-Json -Depth 20
            $printerGroups.groups[0].groupName | Should -Be 'Corp Printers'
            $printerGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $extensionGroups = $script:capturedPolicyConfigParameters.DlpExtensionGroups | ConvertFrom-Json -Depth 20
            $extensionGroups.groups[0].groupName | Should -Be 'Engineering Files'
            $extensionGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
        }
    }

    It 'updates endpoint printer groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpPrinterGroupsPsws         = @(
                                '{"groupName":"Corp Printers","groupId":"printer-group-1","printers":[{"alias":"Finance Printer","name":"HP Finance","usbPrinter":"false"}]}'
                            )
                            DlpRemovableMediaGroupsPsws  = @(
                                '{"groupName":"Allowed USB","groupId":"group-1","removableMedia":[{"alias":"USB 1","serialNumberId":"serial-1"}]}'
                            )
                            DlpExtensionGroupsPsws       = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad"]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @(
                                '{"Value":"true","Setting":"AdvancedClassificationEnabled"}'
                            )
                            DlpAppGroupsPsws             = @('{"Name":"Apps"}')
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Set-PurviewEndpointDlpPrinterGroup -Name 'Corp Printers' -Printer @(
                [pscustomobject]@{
                    Alias               = 'Copilot Printer'
                    FriendlyPrinterName = 'Copilot Friendly Printer'
                }
            ) -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpPrinterGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'Corp Printers'
            $updatedGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $updatedGroups.groups[0].printers[0].alias | Should -Be 'Copilot Printer'
            $updatedGroups.groups[0].printers[0].name | Should -Be 'Copilot Friendly Printer'
            $updatedGroups.groups[0].printers[0].usbPrinter | Should -Be 'false'
            $removableGroups = $script:capturedPolicyConfigParameters.DlpRemovableMediaGroups | ConvertFrom-Json -Depth 20
            $removableGroups.groups[0].groupName | Should -Be 'Allowed USB'
            $removableGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $extensionGroups = $script:capturedPolicyConfigParameters.DlpExtensionGroups | ConvertFrom-Json -Depth 20
            $extensionGroups.groups[0].groupName | Should -Be 'Engineering Files'
            $extensionGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
        }
    }

    It 'removes endpoint printer groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpPrinterGroupsPsws         = @(
                                '{"groupName":"Corp Printers","groupId":"printer-group-1","printers":[{"alias":"Finance Printer","name":"HP Finance","usbPrinter":"false"}]}',
                                '{"groupName":"Shared Printers","groupId":"printer-group-2","printers":[{"alias":"Ops Printer","name":"HP Ops","usbPrinter":"false"}]}'
                            )
                            DlpRemovableMediaGroupsPsws  = @()
                            DlpExtensionGroupsPsws       = @()
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Remove-PurviewEndpointDlpPrinterGroup -Name 'Corp Printers' -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpPrinterGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'Shared Printers'
        }
    }

    It 'updates endpoint file extension groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpExtensionGroupsPsws       = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad"]}'
                            )
                            DlpPrinterGroupsPsws         = @()
                            DlpRemovableMediaGroupsPsws  = @(
                                '{"groupName":"Allowed USB","groupId":"group-1","removableMedia":[{"alias":"USB 1","serialNumberId":"serial-1"}]}'
                            )
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Set-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -Extension @('.cad', 'step') -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpExtensionGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'Engineering Files'
            $updatedGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
            $updatedGroups.groups[0].extensions | Should -Be @('cad', 'step')
            $removableGroups = $script:capturedPolicyConfigParameters.DlpRemovableMediaGroups | ConvertFrom-Json -Depth 20
            $removableGroups.groups[0].groupName | Should -Be 'Allowed USB'
            $removableGroups.groups[0].PSObject.Properties.Name | Should -Not -Contain 'groupId'
        }
    }

    It 'removes endpoint file extension groups through Set-PolicyConfig' {
        InModuleScope PurviewInternals {
            $script:capturedPolicyConfigParameters = $null

            Mock Get-PurviewPageHeader { @{ 'x-clientpage' = 'settings_appview@scc-runtime' } } -ParameterFilter { $Page -eq 'EndpointDlp' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            DlpExtensionGroupsPsws       = @(
                                '{"groupName":"Engineering Files","groupId":"ext-group-1","extensions":["cad"]}',
                                '{"groupName":"Archive Files","groupId":"ext-group-2","extensions":["zip"]}'
                            )
                            DlpPrinterGroupsPsws         = @()
                            DlpRemovableMediaGroupsPsws  = @()
                            EndpointDlpGlobalSettingsPsws = @()
                            DlpAppGroupsPsws             = @()
                            SiteGroupsPsws               = @()
                            DlpNetworkShareGroups        = '{"groups":[]}'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {
                $script:capturedPolicyConfigParameters = $Parameters
                [pscustomobject]@{
                    Status = 'Success'
                }
            } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }

            Remove-PurviewEndpointDlpFileExtensionGroup -Name 'Engineering Files' -Confirm:$false

            $updatedGroups = $script:capturedPolicyConfigParameters.DlpExtensionGroups | ConvertFrom-Json -Depth 20
            $updatedGroups.groups | Should -HaveCount 1
            $updatedGroups.groups[0].groupName | Should -Be 'Archive Files'
        }
    }

    It 'returns DLP alert insights with admin-friendly counts and filtering' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-xsrf-token' = 'token' } } -ParameterFilter { $Page -eq 'Home' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            StartTime = '2026-05-23T00:00:00Z'
                            EndTime = '2026-05-30T00:00:00Z'
                            FullFileEvidenceSettings = [pscustomobject]@{
                                FileEvidenceIsEnabled = $true
                            }
                            Policies = @(
                                [pscustomobject]@{
                                    PolicyName = 'Default policy for Teams'
                                    Workload = 'Teams'
                                    AlertsGenerated = 2
                                    Rules = @(
                                        [pscustomobject]@{ RuleName = 'Teams rule' }
                                    )
                                },
                                [pscustomobject]@{
                                    PolicyName = 'Default Office 365 DLP policy'
                                    Workload = 'SharePoint,Exchange,OneDriveForBusiness'
                                    AlertsGenerated = 3
                                    Rules = @(
                                        [pscustomobject]@{ RuleName = 'Exchange rule' },
                                        [pscustomobject]@{ RuleName = 'SharePoint rule' }
                                    )
                                }
                            )
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetDlpAlertAgentPolicyInsight' }

            $result = Get-PurviewDlpAlertInsight -Workload 'Teams'
            $result.PolicyCount | Should -Be 1
            $result.RuleCount | Should -Be 1
            $result.TotalAlertsGenerated | Should -Be 2
            $result.Policies[0].PolicyName | Should -Be 'Default policy for Teams'
            $result.FullFileEvidenceSettings.FileEvidenceIsEnabled | Should -BeTrue
        }
    }

    It 'returns DSI investigations through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-xsrf-token' = 'token' } } -ParameterFilter { $Page -eq 'Dsi' }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            InvestigationName = 'Payroll Exfiltration'
                            Id = 'inv-001'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetInvestigation' }

            $result = Get-PurviewInvestigation -Name 'Payroll*'
            $result | Should -HaveCount 1
            $result[0].InvestigationName | Should -Be 'Payroll Exfiltration'
        }
    }

    It 'returns premium usage with admin-friendly combined breakdowns' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{ 'x-xsrf-token' = 'token' } } -ParameterFilter { $Page -eq 'LicenseUsage' }
            Mock Invoke-PurviewPageRequest {
                [pscustomobject]@{
                    licenseSummary = [pscustomobject]@{
                        totalPurchasedSeats = 10
                        totalProtectedUsers = 12
                        overUsageCount = 2
                        compliantUsageCount = 8
                    }
                    reportingDate = '2026-05-25T00:00:00'
                    complianceState = 'OverUsage'
                }
            } -ParameterFilter { $Path -eq '/apiproxy/cbill/LicenseUsage/E5TenantUsage?date=2026-05-30T00%3A00%3A00.000Z' }
            Mock Invoke-PurviewPageRequest {
                [pscustomobject]@{
                    solutionBreakdowns = @(
                        [pscustomobject]@{
                            solutionName = 'Audit'
                            overUsageCount = 2
                        },
                        [pscustomobject]@{
                            solutionName = 'Data Loss Prevention'
                            overUsageCount = 0
                        }
                    )
                    reportingDate = '2026-05-25T00:00:00'
                    complianceState = 'OverUsage'
                }
            } -ParameterFilter { $Path -eq '/apiproxy/cbill/LicenseUsage/E5TenantSolutionBreakdown?date=2026-05-30T00%3A00%3A00.000Z' }
            Mock Invoke-PurviewPageRequest {
                [pscustomobject]@{
                    licenseTypeBreakdowns = @(
                        [pscustomobject]@{
                            licenseName = 'Microsoft 365 E5'
                            totalLicenses = 10
                        }
                    )
                    reportingDate = '2026-05-25T00:00:00'
                }
            } -ParameterFilter { $Path -eq '/apiproxy/cbill/LicenseUsage/E5TenantLicenseBreakdown?date=2026-05-30T00%3A00%3A00.000Z' }

            $result = Get-PurviewPremiumUsage -AsOf ([datetime]'2026-05-30T00:00:00Z')
            $result.ComplianceState | Should -Be 'OverUsage'
            $result.LicenseSummary.totalProtectedUsers | Should -Be 12
            $result.OverUsageSolutions | Should -HaveCount 1
            $result.OverUsageSolutions[0].solutionName | Should -Be 'Audit'
            $result.LicenseTypeBreakdowns[0].licenseName | Should -Be 'Microsoft 365 E5'
            $result.Raw.RequestedAsOf | Should -Be '2026-05-30T00:00:00.000Z'
            Should -Invoke Invoke-PurviewPageRequest -Times 3 -Exactly
        }
    }

    It 'returns retention labels through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultCode = 'NoContent'
                    ResultData = $null
                }
            } -ParameterFilter { $Name -eq 'GetRetentionLabel' }

            @(Get-PurviewRetentionLabel) | Should -HaveCount 0
        }
    }

    It 'returns retention policies through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @(
                        [pscustomobject]@{
                            Name = 'Exchange'
                            Workload = 'Exchange, SharePoint'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetRetentionPolicy' }

            $result = Get-PurviewRetentionPolicy
            $result.Name | Should -Be 'Exchange'
            $result.Workload | Should -Be 'Exchange, SharePoint'
        }
    }

    It 'returns Exchange legacy retention policies through the admin command surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewAdminApiCommand {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name                  = 'Default MRM Policy'
                            Identity              = 'Default MRM Policy'
                            RetentionPolicyTagLinks = @('Never Delete')
                            IsDefault             = $true
                        },
                        [pscustomobject]@{
                            Name      = 'ArbitrationMailbox'
                            Identity  = 'ArbitrationMailbox'
                            IsDefault = $false
                        }
                    )
                }
            } -ParameterFilter { $CmdletName -eq 'Get-RetentionPolicy' }

            $result = Get-PurviewExchangeRetentionPolicy -Name 'Default*'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Default MRM Policy'
            $result[0].IsDefault | Should -BeTrue
        }
    }

    It 'returns Exchange legacy retention tags through the admin command surface' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewAdminApiCommand {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name             = '1 Month Delete'
                            Identity         = '1 Month Delete'
                            Type             = 'Personal'
                            RetentionAction  = 'DeleteAndAllowRecovery'
                        }
                    )
                }
            } -ParameterFilter { $CmdletName -eq 'Get-RetentionPolicyTag' }

            $result = Get-PurviewExchangeRetentionTag
            $result | Should -HaveCount 1
            $result[0].Type | Should -Be 'Personal'
            $result[0].RetentionAction | Should -Be 'DeleteAndAllowRecovery'
        }
    }

    It 'returns journal rule state with transport configuration context' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewAdminApiCommand {
                [pscustomobject]@{
                    value = @()
                }
            } -ParameterFilter { $CmdletName -eq 'Get-JournalRule' }

            Mock Invoke-PurviewAdminApiCommand {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Name                      = 'Transport Settings'
                            JournalingReportNdrTo     = '<>'
                            VoicemailJournalingEnabled = $true
                        }
                    )
                }
            } -ParameterFilter { $CmdletName -eq 'Get-TransportConfig' }

            $result = Get-PurviewJournalRule
            $result.RuleCount | Should -Be 0
            $result.HasRules | Should -BeFalse
            $result.HasAlternateJournalingMailbox | Should -BeFalse
            $result.VoicemailJournalingEnabled | Should -BeTrue
            $result.TransportConfig.Name | Should -Be 'Transport Settings'
        }
    }

    It 'returns records management settings with admin-friendly normalized properties' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }

            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = $false } } -ParameterFilter { $Name -eq 'GetRecordsManagementAdvancedRecordVersioningDisabled' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = $true } } -ParameterFilter { $Name -eq 'GetRecordsManagementAllowKeepLabelDeletionSharePoint' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = $true } } -ParameterFilter { $Name -eq 'GetRecordsManagementAllowKeepLabelDeletionOneDrive' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = $false } } -ParameterFilter { $Name -eq 'GetRecordsManagementMetadataEditBlockingEnabled' }

            $result = Get-PurviewRecordsManagementSetting
            $result.EnableRecordVersioning | Should -BeTrue
            $result.AllowDeletionOnSharePoint | Should -BeTrue
            $result.AllowDeletionOnOneDrive | Should -BeTrue
            $result.AllowEditingRecordProperties | Should -BeTrue
            $result.Raw.AdvancedRecordVersioningDisabled.value | Should -BeFalse
            $result.Raw.MetadataEditBlockingEnabled.value | Should -BeFalse
        }
    }

    It 'returns app retention policies through the registry-backed preview route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultCode = 'NoContent'
                    ResultData = $null
                }
            } -ParameterFilter { $Name -eq 'GetAppRetentionPolicy' -and $AllowUnstable }

            @(Get-PurviewAppRetentionPolicy) | Should -HaveCount 0
        }
    }

    It 'returns retention label policies through the registry-backed stable route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultCode = 'Success'
                    ResultData = @(
                        [pscustomobject]@{
                            Name                = 'Exchange'
                            Guid                = '2ee4ef11-1060-4a28-b7a1-41d73fea68ec'
                            RetentionRuleTypes  = @('Default')
                            HasRules            = $false
                        },
                        [pscustomobject]@{
                            Name                = 'Copilot Lab App Retention 1780252806878'
                            Guid                = 'b08ccad8c-f705-4729-83c8-aa3c703e1efe'
                            RetentionRuleTypes  = @()
                            ExchangeLocation    = @('All')
                            SharePointLocation  = @('All')
                            OneDriveLocation    = @('All')
                            ModernGroupLocation = @('All')
                            RestrictiveRetention = $false
                            HasRules            = $true
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetRetentionLabelPolicy' }

            $result = Get-PurviewRetentionLabelPolicy
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Copilot Lab App Retention 1780252806878'
            $result[0].ExchangeLocation | Should -Be @('All')
            $result[0].RestrictiveRetention | Should -BeFalse
        }
    }

    It 'returns an empty collection when only the built-in Exchange retention policy remains' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultCode = 'Success'
                    ResultData = @(
                        [pscustomobject]@{
                            Name               = 'Exchange'
                            Guid               = '2ee4ef11-1060-4a28-b7a1-41d73fea68ec'
                            RetentionRuleTypes = @('Default')
                            HasRules           = $false
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetRetentionLabelPolicy' }

            $result = Get-PurviewRetentionLabelPolicy
            @($result).Count | Should -Be 0
        }
    }

    It 'returns trainable classifier metadata through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }
            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        id               = 'classifier-1'
                        name             = 'Source code'
                        type             = 'GlobalOOB'
                        subType          = 'Regular'
                        businessFunction = 'IP & Trade Secrets'
                        applications     = 'MIP'
                        allowedLanguages = @('en')
                        isDeprecated     = $false
                    }
                )
            } -ParameterFilter { $Name -eq 'GetTrainableClassifierMetadata' }

            $result = Get-PurviewTrainableClassifier
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'Source code'
            $result[0].Applications | Should -Be 'MIP'
            $result[0].AllowedLanguages | Should -Be @('en')
        }
    }

    It 'returns merged trainable classifier model detail when requested' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }
            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        id               = 'classifier-1'
                        name             = 'Source code'
                        type             = 'GlobalOOB'
                        subType          = 'Regular'
                        businessFunction = 'IP & Trade Secrets'
                        applications     = 'MIP'
                        allowedLanguages = @('en')
                        isDeprecated     = $false
                    }
                )
            } -ParameterFilter { $Name -eq 'GetTrainableClassifierMetadata' }
            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        CategoryId           = 'classifier-1'
                        DisplayName          = 'Source code'
                        IsPublished          = $true
                        IsOOB                = $true
                        ModelStatus          = 'Stable'
                        JobProcessedStatus   = 'Published'
                        CreatedDateTime      = '2025-04-21T22:04:44Z'
                        LastModifiedDateTime = '2025-04-21T22:04:44Z'
                        CreatorUPN           = $null
                        LastModifiedUserName = 'Microsoft'
                        TrainingLocations    = @()
                        IterationStats       = @()
                    }
                )
            } -ParameterFilter { $Name -eq 'GetTrainableClassifierModel' }

            $result = Get-PurviewTrainableClassifier -Detailed -Name 'Source*'
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Source code'
            $result[0].IsPublished | Should -BeTrue
            $result[0].ModelStatus | Should -Be 'Stable'
            $result[0].Metadata.name | Should -Be 'Source code'
        }
    }

    It 'returns Communication Compliance policy summaries through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Id                   = 'policy-1'
                            Name                 = 'User-reported messages'
                            Description          = 'System policy'
                            IsSystemPolicy       = $true
                            PendingCount         = 0
                            ResolvedCount        = 0
                            EscalatedCount       = 0
                            Reviewers            = @('reviewer@contoso.com')
                            CreatedBy            = 'admin@contoso.com'
                            CreatedDateTime      = '2024-05-15T22:37:03.3444236Z'
                            LastModifiedDateTime = '2026-05-30T01:00:37.3382359Z'
                            CaseId               = 'case-1'
                            Status               = [pscustomobject]@{
                                State = 'Active'
                            }
                            PolicyHealth         = [pscustomobject]@{
                                SupervisionPolicyState = 'Active'
                            }
                            RefRule              = [pscustomobject]@{
                                RevieweeContentSources = @(
                                    [pscustomobject]@{
                                        Workloads = @('TeamsUserReporting')
                                    }
                                )
                            }
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetCommunicationCompliancePolicy' }

            $result = Get-PurviewCommunicationCompliancePolicy -SystemOnly
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'User-reported messages'
            $result[0].IsSystemPolicy | Should -BeTrue
            $result[0].Workloads | Should -Be @('TeamsUserReporting')
        }
    }

    It 'returns Communication Compliance notice templates through the live-backed list route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'CommunicationCompliance' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            Id                   = 'template-1'
                            Name                 = 'policy-escalation'
                            DisplayName          = 'Policy escalation notice'
                            Description          = 'Sent when escalation occurs.'
                            CreatedDateTime      = '2026-05-30T09:27:08.0000000Z'
                            LastModifiedDateTime = '2026-05-30T09:27:09.0000000Z'
                        }
                    )
                }
            } -ParameterFilter {
                $Name -eq 'GetCommunicationComplianceNoticeTemplate' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }

            $result = Get-PurviewCommunicationComplianceNoticeTemplate -Name 'policy-*'
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Policy escalation notice'
            $result[0].CreatedDateTime | Should -Be ([datetime]'2026-05-30T09:27:08.0000000Z')
        }
    }

    It 'returns Communication Compliance settings with parsed values' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'CommunicationCompliance' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    SettingType          = 'Privacy'
                    Value                = '{"AnonymizeUserName":true}'
                    Id                   = 'setting-privacy'
                    SecondaryKey         = 'Privacy'
                    CreatedDateTime      = '2025-11-23T20:37:41.7599022Z'
                    LastModifiedDateTime = '2025-11-23T20:37:41.9467786Z'
                }
            } -ParameterFilter {
                $Name -eq 'GetCommunicationCompliancePrivacySetting' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    SettingType          = 'CrossPolicyRemediation'
                    Value                = '{"CPREnabled":true}'
                    Id                   = 'setting-cross-policy'
                    SecondaryKey         = 'CrossPolicyRemediation'
                    CreatedDateTime      = '2026-05-30T09:28:39.2404344Z'
                    LastModifiedDateTime = '2026-05-30T09:28:39.6197035Z'
                }
            } -ParameterFilter {
                $Name -eq 'GetCommunicationComplianceCrossPolicyRemediationSetting' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    SettingType          = 'PolicyMatchPreservation'
                    Value                = '{"PreservationPeriodInDays":365}'
                    Id                   = 'setting-preservation'
                    SecondaryKey         = 'PolicyMatchPreservation'
                    CreatedDateTime      = '2026-05-30T09:29:25.0560432Z'
                    LastModifiedDateTime = '2026-05-30T09:29:25.0671732Z'
                }
            } -ParameterFilter {
                $Name -eq 'GetCommunicationCompliancePolicyMatchPreservationSetting' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime'
            }

            $result = Get-PurviewCommunicationComplianceSetting
            $result | Should -HaveCount 3
            ($result | Where-Object SettingType -eq 'Privacy').ParsedValue.AnonymizeUserName | Should -BeTrue
            ($result | Where-Object SettingType -eq 'CrossPolicyRemediation').ParsedValue.CPREnabled | Should -BeTrue
            ($result | Where-Object SettingType -eq 'PolicyMatchPreservation').ParsedValue.PreservationPeriodInDays | Should -Be 365

            $filteredResult = Get-PurviewCommunicationComplianceSetting -SettingType PolicyMatchPreservation
            $filteredResult | Should -HaveCount 1
            $filteredResult[0].SecondaryKey | Should -Be 'PolicyMatchPreservation'
            $filteredResult[0].CreatedDateTime | Should -Be ([datetime]'2026-05-30T09:29:25.0560432Z')
        }
    }

    It 'returns the communication compliance service setting through the live-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'CommunicationCompliance' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    Id                  = 'service-settings'
                    IsMaintenanceMode   = $false
                    ShouldRedirectToCcs = $true
                }
            } -ParameterFilter { $Name -eq 'GetCommunicationComplianceServiceSetting' -and $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' }

            $result = Get-PurviewCommunicationComplianceServiceSetting
            $result.Id | Should -Be 'service-settings'
            $result.IsMaintenanceMode | Should -BeFalse
            $result.ShouldRedirectToCcs | Should -BeTrue
        }
    }

    It 'returns normalized Communication Compliance capability checks' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'settings_appview@scc-runtime'
                }
            } -ParameterFilter { $Page -eq 'CommunicationCompliance' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    CBACAlias               = 'CommunicationCompliance'
                    CBACCheckResult         = $true
                    CheckAll                = $true
                    ResultDetails           = 'CapabilityMatched'
                    CBACCheckDiagnosticInfo = ''
                    Capabilities            = @()
                }
            } -ParameterFilter {
                $Name -eq 'TestCommunicationComplianceCapability' -and
                $Headers['x-clientpage'] -eq 'settings_appview@scc-runtime' -and
                $Body.CBACAlias -eq 'CommunicationCompliance'
            }

            $result = Test-PurviewCommunicationComplianceCapability
            $result.Alias | Should -Be 'CommunicationCompliance'
            $result.CheckResult | Should -BeTrue
            $result.ResultDetails | Should -Be 'CapabilityMatched'
            $result.Capabilities | Should -Be @()
        }
    }

    It 'returns data connectors with admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/Ingestion/NativeConnectorSetup/NativeConnectorsInfo'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorCatalog' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage'  = 'dataconnector_allconnectors@datagovernance'
                    'x-servicetype' = 'Ingestion'
                }
            } -ParameterFilter { $Page -eq 'DataConnector' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = $null
                    Results      = @(
                        [pscustomobject]@{
                            Name                          = 'connector-1'
                            DisplayName                   = 'Webex Connector'
                            ContentSourceApplication      = 'Cisco Webex'
                            ConnectorCategory             = 'Message'
                            Category                      = 'Instant Messaging'
                            Publisher                     = '17a-4, llc'
                            IsBuiltIn                     = $false
                            IsInPreview                   = $false
                            IsPartnerBuilt                = $true
                            IsJobCreationDisabled         = $false
                            DefaultAutomaticMappingStatus = $true
                            AutomaticMappingProperty      = 'EmailAddress'
                            CustomUserMappingProperty     = ''
                            DocumentationLink             = 'https://example.test/webex'
                            ConnectorUrl                  = 'https://connector.example.test'
                            SignInLink                    = 'https://signin.example.test'
                            SupportLink                   = 'https://support.example.test'
                            ItemClass                     = 'ipm.externaldata.conversation.webex'
                            SupportedGeographies          = 'Central US;West Europe'
                        },
                        [pscustomobject]@{
                            Name                          = 'connector-2'
                            DisplayName                   = 'HR Importer'
                            ContentSourceApplication      = 'HR Importer'
                            ConnectorCategory             = 'File'
                            Category                      = 'HR'
                            Publisher                     = 'Microsoft'
                            IsBuiltIn                     = $true
                            IsInPreview                   = $true
                            IsPartnerBuilt                = $false
                            IsJobCreationDisabled         = $true
                            DefaultAutomaticMappingStatus = $false
                            AutomaticMappingProperty      = 'EmployeeId'
                            CustomUserMappingProperty     = 'Alias'
                            DocumentationLink             = 'https://example.test/hr'
                            ConnectorUrl                  = 'https://hr.example.test'
                            SignInLink                    = 'https://signin.hr.example.test'
                            SupportLink                   = 'https://support.hr.example.test'
                            ItemClass                     = 'ipm.externaldata.file.hr'
                            SupportedGeographies          = 'East US'
                        }
                    )
                }
            } -ParameterFilter {
                $Path -match '^/Ingestion/NativeConnectorSetup/NativeConnectorsInfo\?correlationId=' -and
                $Path -match '&locale=en-us$' -and
                $Headers['x-clientpage'] -eq 'dataconnector_allconnectors@datagovernance' -and
                $Headers['x-servicetype'] -eq 'Ingestion'
            }

            $result = Get-PurviewDataConnector -Category 'Instant*' -PartnerBuiltOnly
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Webex Connector'
            $result[0].ConnectorCategory | Should -Be 'Message'
            $result[0].SupportedGeographies | Should -Be @('Central US', 'West Europe')
            $result[0].ConnectorUrl | Should -Be 'https://connector.example.test'
            $result[0].Raw.Name | Should -Be 'connector-1'
        }
    }

    It 'throws when the data connector catalog returns an error envelope' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/Ingestion/NativeConnectorSetup/NativeConnectorsInfo'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorCatalog' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage'  = 'dataconnector_allconnectors@datagovernance'
                    'x-servicetype' = 'Ingestion'
                }
            } -ParameterFilter { $Page -eq 'DataConnector' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = 'Data connectors are unavailable.'
                    Results      = @()
                }
            }

            { Get-PurviewDataConnector } | Should -Throw '*Data connectors are unavailable.*'
        }
    }

    It 'returns data connector status with readiness and current jobs (<Shape>)' -ForEach @(
        @{ Shape = 'legacy displayName takes precedence'; TenantProperties = @{ displayName = 'Share My Labs'; name = 'Other name' } }
        @{ Shape = 'live name'; TenantProperties = @{ name = 'Share My Labs'; countryLetterCode = 'US' } }
        @{ Shape = 'blank displayName'; TenantProperties = @{ displayName = ' '; name = 'Share My Labs' } }
    ) {
        InModuleScope PurviewInternals -Parameters @{ TenantProperties = $TenantProperties } {
            Mock Get-PurviewAccount {
                [pscustomobject]@{
                    TenantProperties = [pscustomobject]$TenantProperties
                }
            }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/dgs/Item/GetTenantLicense'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorTenantLicense' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method      = 'POST'
                    path        = '/Ingestion/ConnectorProvisioningInfo'
                    contentType = 'application/json'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorProvisioningInfo' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/Ingestion/NativeConnectorJob/hasValidLicense'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorLicenseStatus' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/Ingestion/NativeConnectorJob'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDataConnectorJob' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'dataconnector_allconnectors@datagovernance'
                }
            } -ParameterFilter { $Page -eq 'DataConnector' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'dataconnector_myconnectors@datagovernance'
                    'x-servicetype' = 'Ingestion'
                }
            } -ParameterFilter { $Page -eq 'DataConnectorStatus' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = $null
                    License      = 'E5'
                }
            } -ParameterFilter {
                $Path -eq '/dgs/Item/GetTenantLicense' -and
                $Method -eq 'GET' -and
                $Headers['x-clientpage'] -eq 'dataconnector_allconnectors@datagovernance'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = $null
                    Results      = [pscustomobject]@{
                        CanUseConnectorService = $true
                        HasStorageAccount      = $true
                        AlreadyInUseJobNames   = [pscustomobject]@{
                            SlackImport = @('existing')
                        }
                    }
                }
            } -ParameterFilter {
                $Path -match '^/Ingestion/ConnectorProvisioningInfo\?correlationId=.*&locale=en-us$' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Body.TenantName -eq 'Share My Labs' -and
                $Headers['x-clientpage'] -eq 'dataconnector_myconnectors@datagovernance' -and
                $Headers['x-servicetype'] -eq 'Ingestion'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = $null
                    Results      = $true
                }
            } -ParameterFilter {
                $Path -match '^/Ingestion/NativeConnectorJob/hasValidLicense\?correlationId=.*&locale=en-us$' -and
                $Method -eq 'GET'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ErrorMessage = $null
                    Results      = @(
                        [pscustomobject]@{
                            Name = 'SlackImport'
                            Id   = 'job-1'
                        }
                    )
                }
            } -ParameterFilter {
                $Path -match '^/Ingestion/NativeConnectorJob\?correlationId=.*&locale=en-us$' -and
                $Method -eq 'GET'
            }

            $result = Get-PurviewDataConnectorStatus
            $result.TenantName | Should -Be 'Share My Labs'
            $result.TenantLicense | Should -Be 'E5'
            $result.HasValidLicense | Should -BeTrue
            $result.CanUseConnectorService | Should -BeTrue
            $result.HasStorageAccount | Should -BeTrue
            $result.IsReady | Should -BeTrue
            $result.InUseJobNames | Should -Be @('SlackImport')
            $result.JobCount | Should -Be 1
            $result.Jobs[0].Name | Should -Be 'SlackImport'
            $result.Jobs[0].Id | Should -Be 'job-1'
            Should -Invoke Invoke-PurviewProxyRequest -Exactly -Times 1 -ParameterFilter {
                $Path -like '/Ingestion/ConnectorProvisioningInfo?*' -and $Body.TenantName -eq 'Share My Labs'
            }
        }
    }

    It 'requires an explicit connector tenant name when both tenant properties are <Shape>' -ForEach @(
        @{ Shape = 'absent'; TenantProperties = @{ countryLetterCode = 'US' } }
        @{ Shape = 'blank'; TenantProperties = @{ displayName = ' '; name = '' } }
    ) {
        InModuleScope PurviewInternals -Parameters @{ TenantProperties = $TenantProperties } {
            Mock Get-PurviewAccount {
                [pscustomobject]@{
                    FriendlyName     = 'Account friendly name'
                    TenantProperties = [pscustomobject]$TenantProperties
                }
            }

            $failure = { Get-PurviewDataConnectorStatus } | Should -Throw -PassThru
            $failure.Exception.Message | Should -BeExactly 'Unable to resolve the tenant display name required by the My connectors provisioning route. Pass -TenantName explicitly.'
        }
    }

    It 'returns device filter metadata from the live-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/mtp/ndr/dlpmachines/filters'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDeviceFilter' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'Devices@wicd-cloud'
                }
            } -ParameterFilter { $Page -eq 'Device' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    ConfigStatuses  = @('Updated', 'NotAvailable')
                    PolicyStatuses  = @('Updated', 'NotUpdated')
                    OsVersions      = @('Other', '25H2')
                    OsPlatforms     = @('macOS', 'Windows11')
                    ValidUserStatus = $null
                }
            } -ParameterFilter {
                $Path -eq '/mtp/ndr/dlpmachines/filters?lookingBackInDays=30' -and
                $Method -eq 'GET' -and
                $Headers['x-clientpage'] -eq 'Devices@wicd-cloud'
            }

            $result = Get-PurviewDeviceFilter
            $result.OsPlatforms | Should -Be @('macOS', 'Windows11')
            $result.OsVersions | Should -Be @('Other', '25H2')
            $result.ConfigurationStatuses | Should -Be @('Updated', 'NotAvailable')
            $result.PolicyStatuses | Should -Be @('Updated', 'NotUpdated')
            $result.LookingBackInDays | Should -Be 30
        }
    }

    It 'returns devices with admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method = 'GET'
                    path   = '/mtp/ndr/dlpmachines'
                }
            } -ParameterFilter { $Name -eq 'GetPurviewDevice' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'Devices@wicd-cloud'
                }
            } -ParameterFilter { $Page -eq 'Device' }

            Mock Invoke-PurviewProxyRequest {
                @(
                    [pscustomobject]@{
                        ComputerDnsName                    = 'desktop-elp1toi'
                        DlpUpn                             = 'nathan@example.test'
                        OsPlatform                         = 'Windows11'
                        OsVersion                          = '25H2'
                        HealthStatus                       = 'Active'
                        LastSeen                           = '2026-05-30T03:24:22.7316736Z'
                        SenseMachineId                     = 'machine-1'
                        ConfigurationStatus                = 'Updated'
                        PolicyStatus                       = 'NotAvailable'
                        DlpPolicyLastModifiedTimeUTC       = '2025-11-27T06:35:01Z'
                        IsDlpEnabled                       = $true
                        HasDlpValidUpn                     = $true
                        IsDefenderRealTimeProtectionEnabled = $true
                        IsDefenderBehaviorMonitoringEnabled = $true
                        DefenderEngineVersion              = '1.1.26040.8'
                        DefenderVersionStatus              = 'NotAvailable'
                        OsProcessor                        = 'x64'
                        OsBuild                            = 26200
                        OsRevision                         = 8246
                        LastIpAddress                      = '192.168.1.101'
                        FirstTimeOnboardedUTC              = '2026-03-21T23:07:29.0945366Z'
                    },
                    [pscustomobject]@{
                        ComputerDnsName               = 'Aarons-Virtual-Machine'
                        DlpUpn                        = 'aaron@example.test'
                        OsPlatform                    = 'macOS'
                        OsVersion                     = 'Tahoe 26.3'
                        HealthStatus                  = 'InactiveRecent'
                        LastSeen                      = '2026-05-14T04:11:15.545658Z'
                        SenseMachineId                = 'machine-2'
                        ConfigurationStatus           = 'Updated'
                        PolicyStatus                  = 'Updated'
                        DlpPolicyLastModifiedTimeUTC  = '2025-11-27T06:35:01Z'
                        IsDlpEnabled                  = $true
                        HasDlpValidUpn                = $true
                        IsDlpAccessibilityAccessApproved = $true
                        IsDlpFullDiskAccessApproved   = $true
                        IsDlpEndpointSecurityClientCreated = $true
                        IsDlpNetworkAgentStarted      = $true
                        DefenderPackageVersionForMac  = '101.26032.0016'
                        DefenderEngineVersion         = '101.26032.0016'
                        DefenderVersionStatus         = 'NotAvailable'
                        OsProcessor                   = 'x64'
                        OsBuild                       = 1
                        LastIpAddress                 = '192.168.1.182'
                    }
                )
            } -ParameterFilter {
                $Path -eq '/mtp/ndr/dlpmachines?lookingBackInDays=30&pageSize=50&pageIndex=1' -and
                $Headers['x-clientpage'] -eq 'Devices@wicd-cloud'
            }

            $result = Get-PurviewDevice -ActiveOnly -OsPlatform 'Windows11'
            $result | Should -HaveCount 1
            $result[0].Name | Should -Be 'desktop-elp1toi'
            $result[0].UserPrincipalName | Should -Be 'nathan@example.test'
            $result[0].LastSeen | Should -Be ([datetime]'2026-05-30T03:24:22.7316736Z')
            $result[0].IsDefenderRealTimeProtectionEnabled | Should -BeTrue
            $result[0].Raw.SenseMachineId | Should -Be 'machine-1'
        }
    }

    It 'returns device health counts from the live-backed report queries' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'reportdeviceshealth@mip'
                }
            } -ParameterFilter { $Page -eq 'DeviceHealth' }

            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ Count = 2 } } -ParameterFilter { $Name -eq 'GetPurviewDeviceUpdatedCountLast1Day' -and $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ Count = 2 } } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast1Day' -and $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ Count = 2 } } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast3Day' -and $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ Count = 3 } } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast7Day' -and $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip' }
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ Count = 5 } } -ParameterFilter { $Name -eq 'GetPurviewDeviceCountLast30Day' -and $Headers['x-clientpage'] -eq 'reportdeviceshealth@mip' }

            $result = Get-PurviewDeviceHealth
            $result.UpdatedLast1DayCount | Should -Be 2
            $result.Last1DayCount | Should -Be 2
            $result.Last3DayCount | Should -Be 2
            $result.Last7DayCount | Should -Be 3
            $result.Last30DayCount | Should -Be 5
        }
    }

    It 'returns device package download metadata for onboarding and offboarding' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'Onboarding@wicd-cloud'
                }
            } -ParameterFilter { $Page -eq 'DevicePackage' -and $PackageType -eq 'Onboarding' }

            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'Offboarding@wicd-cloud'
                }
            } -ParameterFilter { $Page -eq 'DevicePackage' -and $PackageType -eq 'Offboarding' }

            Mock Invoke-PurviewRegisteredRoute {
                'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=onboarding;05/30/2026 07:24:29;1001'
            } -ParameterFilter {
                $Name -eq 'GetPurviewDeviceOnboardingPackage' -and
                $Headers['x-clientpage'] -eq 'Onboarding@wicd-cloud'
            }

            Mock Invoke-PurviewRegisteredRoute {
                'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=offboarding;05/30/2026 07:23:59;1001'
            } -ParameterFilter {
                $Name -eq 'GetPurviewDeviceOffboardingPackage' -and
                $Headers['x-clientpage'] -eq 'Offboarding@wicd-cloud'
            }

            $onboarding = Get-PurviewDevicePackage
            $offboarding = Get-PurviewDevicePackage -PackageType Offboarding

            $onboarding.PackageType | Should -Be 'Onboarding'
            $onboarding.DownloadUri.AbsoluteUri | Should -Be 'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=onboarding'
            $onboarding.GeneratedAt | Should -Be ([datetime]'2026-05-30T07:24:29')
            $onboarding.DownloadTokenKind | Should -Be 1001

            $offboarding.PackageType | Should -Be 'Offboarding'
            $offboarding.DownloadUri.AbsoluteUri | Should -Be 'https://api-us3.securitycenter.microsoft.com/Dlp/Packagedownload?token=offboarding'
            $offboarding.GeneratedAt | Should -Be ([datetime]'2026-05-30T07:23:59')
            $offboarding.DownloadTokenKind | Should -Be 1001
        }
    }

    It 'returns OCR settings with admin-friendly normalized properties' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'opticalcharacterrecognition@mip'
                }
            } -ParameterFilter { $Page -eq 'Ocr' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ErrorData  = [pscustomobject]@{ ErrorMessage = '' }
                    ResultData = @(
                        [pscustomobject]@{
                            Mode                   = 'Enable'
                            OcrMode                = 'None'
                            Enabled                = $true
                            IsOcrUsageBlocked      = $true
                            OcrUsageBlockageReason = 'Your Azure Subscription state could not be fetched.'
                            OcrEstimationState     = 'NotStarted'
                            DistributionStatus     = 'Pending'
                            DistributionSyncStatus = 'Unknown'
                            PolicyCategory         = 'Unknown'
                            Workload               = 'None'
                        }
                    )
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewOcrConfiguration' -and
                $Headers['x-clientpage'] -eq 'opticalcharacterrecognition@mip'
            }

            $result = Get-PurviewOcrSetting
            $result.Mode | Should -Be 'Enable'
            $result.OcrMode | Should -Be 'None'
            $result.IsEnabled | Should -BeTrue
            $result.IsUsageBlocked | Should -BeTrue
            $result.UsageBlockageReason | Should -Be 'Your Azure Subscription state could not be fetched.'
            $result.EstimationState | Should -Be 'NotStarted'
            $result.DistributionStatus | Should -Be 'Pending'
        }
    }

    It 'returns a Communication Compliance overview with settings, templates, and policy counts' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewCommunicationComplianceServiceSetting {
                [pscustomobject]@{
                    Id                  = 'setting-1'
                    IsMaintenanceMode   = $false
                    ShouldRedirectToCcs = $true
                }
            }
            Mock Get-PurviewCommunicationCompliancePolicy {
                @(
                    [pscustomobject]@{
                        Name           = 'User-reported messages'
                        IsSystemPolicy = $true
                    },
                    [pscustomobject]@{
                        Name           = 'Custom supervision'
                        IsSystemPolicy = $false
                    }
                )
            }
            Mock Get-PurviewCommunicationComplianceNoticeTemplate {
                @(
                    [pscustomobject]@{
                        Name = 'template-1'
                    }
                )
            }
            Mock Get-PurviewCommunicationComplianceSetting {
                @(
                    [pscustomobject]@{
                        SettingType = 'Privacy'
                    },
                    [pscustomobject]@{
                        SettingType = 'CrossPolicyRemediation'
                    }
                )
            }
            Mock Test-PurviewCommunicationComplianceCapability {
                [pscustomobject]@{
                    CheckResult = $true
                }
            }

            $result = Get-PurviewCommunicationComplianceOverview
            $result.ShouldRedirectToCcs | Should -BeTrue
            $result.PolicyCount | Should -Be 2
            $result.SystemPolicyCount | Should -Be 1
            $result.CustomPolicyCount | Should -Be 1
            $result.NoticeTemplateCount | Should -Be 1
            $result.SettingCount | Should -Be 2
            $result.SettingTypes | Should -Be @('Privacy', 'CrossPolicyRemediation')
            $result.Capability.CheckResult | Should -BeTrue
        }
    }

    It 'returns flattened eDiscovery role mappings through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }
            Mock Invoke-PurviewRegisteredRoute {
                ,@(
                    [pscustomobject]@{
                        displayName    = 'Case Management'
                        roleIdentifier = [pscustomobject]@{
                            roleType = 'RBACRole'
                            name     = 'CaseManagement'
                            roleId   = 'role-1'
                        }
                        roleGroups     = @(
                            [pscustomobject]@{
                                name   = 'OrganizationManagement'
                                roleId = 'group-1'
                            }
                        )
                    }
                )
            } -ParameterFilter { $Name -eq 'GetEDiscoveryRoleMapping' }

            $result = Get-PurviewEDiscoveryRoleMapping -Name 'Case*'
            $result | Should -HaveCount 1
            $result[0].RoleName | Should -Be 'CaseManagement'
            $result[0].RoleGroupNames | Should -Be @('OrganizationManagement')
        }
    }

    It 'returns empty eDiscovery cases through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPortalRequestHeader { @{ 'x-xsrf-token' = 'token' } }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    '@odata.count' = 0
                    value          = @()
                }
            } -ParameterFilter { $Name -eq 'GetEDiscoveryCase' }

            $result = Get-PurviewEDiscoveryCase
            $result | Should -Be @()
        }
    }

    It 'returns normalized Purview role groups through the registry-backed route' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewpermissions@permission'
                }
            } -ParameterFilter { $Page -eq 'Permissions' }

            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        DisplayName          = 'Purview Administrators'
                        RoleIdentifier       = [pscustomobject]@{
                            Name     = 'PurviewAdministrators'
                            RoleId   = 'role-group-1'
                            RoleType = 'Admin'
                        }
                        RBACRoleIdentifiers  = @(
                            [pscustomobject]@{
                                Name   = 'Role Management'
                                RoleId = 'role-1'
                            }
                        )
                        IsEnabled            = $true
                        IsBuiltIn            = $true
                        IsUserRole           = $false
                        Description          = 'Built-in administrators'
                        RoleSet              = 'Purview'
                        RoleAudience         = 'Compliance'
                        CreationDateTime     = '2024-01-01T00:00:00Z'
                        LastModifiedDateTime = '2024-01-02T00:00:00Z'
                    },
                    [pscustomobject]@{
                        DisplayName         = 'Custom Reviewers'
                        RoleIdentifier      = [pscustomobject]@{
                            Name     = 'CustomReviewers'
                            RoleId   = 'role-group-2'
                            RoleType = 'Admin'
                        }
                        RBACRoleIdentifiers = @()
                        IsEnabled           = $false
                        IsBuiltIn           = $false
                        IsUserRole          = $true
                        Description         = 'Custom role group'
                        RoleSet             = 'Custom'
                        RoleAudience        = 'Compliance'
                    }
                )
            } -ParameterFilter {
                $Name -eq 'GetPurviewRoleGroupDefinition' -and
                $Headers['x-clientpage'] -eq 'purviewpermissions@permission'
            }

            $result = Get-PurviewRoleGroup -Name '*Purview*' -Type BuiltIn
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Purview Administrators'
            $result[0].RoleNames | Should -Be @('Role Management')
            $result[0].RoleSet | Should -Be 'Purview'
        }
    }

    It 'returns normalized Purview role definitions with admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewpermissions@permission'
                }
            } -ParameterFilter { $Page -eq 'Permissions' }

            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        DisplayName     = 'Case Management'
                        Description     = 'Manage eDiscovery cases'
                        RoleIdentifier  = [pscustomobject]@{
                            Name     = 'CaseManagement'
                            RoleId   = 'role-1'
                            RoleType = 'RBACRole'
                        }
                        IsEnabled       = $true
                        IsBuiltIn       = $true
                        RolePermissions = [pscustomobject]@{
                            AllowedResourceActions = @(
                                'microsoft.compliance/ComplianceCase/Get',
                                'microsoft.compliance/ComplianceCaseMember/Get'
                            )
                        }
                    },
                    [pscustomobject]@{
                        DisplayName     = 'Obsolete Custom Role'
                        Description     = 'Custom disabled role'
                        RoleIdentifier  = [pscustomobject]@{
                            Name     = 'ObsoleteCustomRole'
                            RoleId   = 'role-2'
                            RoleType = 'RBACRole'
                        }
                        IsEnabled       = $false
                        IsBuiltIn       = $false
                        RolePermissions = [pscustomobject]@{
                            AllowedResourceActions = @(
                                'microsoft.compliance/RecordsManagement/Set'
                            )
                        }
                    }
                )
            } -ParameterFilter {
                $Name -eq 'GetPurviewRoleDefinition' -and
                $Headers['x-clientpage'] -eq 'purviewpermissions@permission'
            }

            $result = Get-PurviewRoleDefinition -Name 'Case*' -Type BuiltIn -Permission 'microsoft.compliance/ComplianceCase*'
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Case Management'
            $result[0].Description | Should -Be 'Manage eDiscovery cases'
            $result[0].IsCustom | Should -BeFalse
            $result[0].AllowedActionCount | Should -Be 2

            $disabled = Get-PurviewRoleDefinition -DisabledOnly
            $disabled | Should -HaveCount 1
            $disabled[0].RoleId | Should -Be 'role-2'
        }
    }

    It 'returns detailed Purview role groups with resolved roles and assignments' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewpermissions@permission'
                }
            } -ParameterFilter { $Page -eq 'Permissions' }

            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        DisplayName         = 'Organization Management'
                        RoleIdentifier      = [pscustomobject]@{
                            Name     = 'OrganizationManagement'
                            RoleId   = 'role-group-1'
                            RoleType = 'RBACRoleGroup'
                        }
                        RBACRoleIdentifiers = @(
                            [pscustomobject]@{
                                Name     = 'CaseManagement'
                                RoleId   = 'role-1'
                                RoleType = 'RBACRole'
                            }
                        )
                        IsEnabled           = $true
                        IsBuiltIn           = $true
                        IsUserRole          = $false
                        RoleSet             = 'UCC'
                        RoleAudience        = 'Tenant'
                    }
                )
            } -ParameterFilter { $Name -eq 'GetPurviewRoleGroupDefinition' }

            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        RoleIdentifier = [pscustomobject]@{
                            Name   = 'CaseManagement'
                            RoleId = 'role-1'
                        }
                        DisplayName    = 'Case Management'
                        IsEnabled      = $true
                        IsBuiltIn      = $true
                        RolePermissions = [pscustomobject]@{
                            AllowedResourceActions = @(
                                'microsoft.compliance/ComplianceCase/Get',
                                'microsoft.compliance/ComplianceCaseMember/Get'
                            )
                        }
                    }
                )
            } -ParameterFilter { $Name -eq 'GetPurviewRoleDefinition' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    DisplayName         = 'Organization Management'
                    RoleIdentifier      = [pscustomobject]@{
                        Name     = 'OrganizationManagement'
                        RoleId   = 'role-group-1'
                        RoleType = 'RBACRoleGroup'
                    }
                    RBACRoleIdentifiers = @(
                        [pscustomobject]@{
                            Name     = 'CaseManagement'
                            RoleId   = 'role-1'
                            RoleType = 'RBACRole'
                        }
                    )
                    IsEnabled           = $true
                    IsBuiltIn           = $true
                    IsUserRole          = $false
                    RoleSet             = 'UCC'
                    RoleAudience        = 'Tenant'
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewRoleGroupDetail' -and
                $Body.RoleIdentifier.RoleId -eq 'role-group-1'
            }

            Mock Invoke-PurviewRegisteredRoute {
                @(
                    [pscustomobject]@{
                        GrantType      = 'Grant'
                        CredIdentifier = [pscustomobject]@{
                            AudienceType = 'TenantUser'
                            AudienceId   = 'user-1'
                            Name         = 'admin@contoso.com'
                            DisplayName  = 'Contoso Admin'
                        }
                        ScopeId         = '00000000-0000-0000-0000-000000000000'
                        ScopeFeature    = 'All'
                        ScopeResourceType = 'All'
                        RoleSet         = 'UCC'
                        RoleAudience    = 'Tenant'
                    }
                )
            } -ParameterFilter {
                $Name -eq 'GetPurviewRoleGroupAssignment' -and
                $Body.RoleIdentifier.RoleId -eq 'role-group-1'
            }

            $result = Get-PurviewRoleGroup -Name 'Organization*' -Detailed
            $result | Should -HaveCount 1
            $result[0].Roles | Should -HaveCount 1
            $result[0].Roles[0].AllowedActions | Should -Contain 'microsoft.compliance/ComplianceCase/Get'
            $result[0].Assignments | Should -HaveCount 1
            $result[0].Assignments[0].AudienceId | Should -Be 'user-1'
            $result[0].AllowedActions | Should -Contain 'microsoft.compliance/ComplianceCaseMember/Get'
            $result[0].DetailRaw.DisplayName | Should -Be 'Organization Management'
        }
    }

    It 'returns live-backed Purview role group permission probes' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewpermissions@permission'
                }
            } -ParameterFilter { $Page -eq 'Permissions' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    body = [pscustomobject]@{
                        Version             = '1'
                        ScopePermissionInfo = [pscustomobject]@{
                            ScopeResourceType = 'Geo'
                        }
                    }
                }
            } -ParameterFilter { $Name -eq 'TestPurviewRoleGroupPermission' }

            Mock Invoke-PurviewRegisteredRoute {
                if ($Body.ScopePermissionInfo.Permission -eq 'microsoft.compliance/RoleGroup/Get') {
                    return [pscustomobject]@{
                        Permission       = $Body.ScopePermissionInfo.Permission
                        Allowed          = $true
                        BlockReason      = $null
                        ScopeInfos       = @([pscustomobject]@{ Scope = 'Global' })
                        RestrictionInfos = @()
                    }
                }

                [pscustomobject]@{
                    Permission       = $Body.ScopePermissionInfo.Permission
                    Allowed          = $false
                    BlockReason      = 'ScopeRestricted'
                    ScopeInfos       = @()
                    RestrictionInfos = @([pscustomobject]@{ Reason = 'Tenant' })
                }
            } -ParameterFilter {
                $Name -eq 'TestPurviewRoleGroupPermission' -and
                $Headers['x-clientpage'] -eq 'purviewpermissions@permission'
            }

            $result = Test-PurviewRoleGroupPermission
            ($result | Where-Object PermissionAction -eq 'Get').Allowed | Should -BeTrue
            ($result | Where-Object PermissionAction -eq 'Set').BlockReason | Should -Be 'ScopeRestricted'
        }
    }

    It 'returns Microsoft Entra roles with admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewaadpermissions@scc'
                }
            } -ParameterFilter { $Page -eq 'EntraRole' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    status = 0
                    error  = 'Succeeded'
                    data   = [pscustomobject]@{
                        CurrentPage = @(
                            [pscustomobject]@{
                                TemplateId  = '62e90394-69f5-4237-9190-012177145e10'
                                Id          = $null
                                Name        = 'Global administrator'
                                Description = 'Full admin role.'
                                Users       = @(
                                    [pscustomobject]@{
                                        Id       = 'user-1'
                                        UserName = 'Nathan McNulty'
                                    },
                                    [pscustomobject]@{
                                        Id       = 'user-2'
                                        UserName = 'SecAdmin'
                                    }
                                )
                            },
                            [pscustomobject]@{
                                TemplateId  = '17315797-102d-40b4-93e0-432062caca18 '
                                Id          = 'tenant-role-2'
                                Name        = 'Compliance administrator'
                                Description = 'Compliance admin role.'
                                Users       = @()
                            }
                        )
                        MorePagesAvailable = $false
                        PagingContext      = $null
                        TotalCount         = -1
                    }
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewEntraRole' -and
                $Headers['x-clientpage'] -eq 'purviewaadpermissions@scc' -and
                $Body.filter.Count -eq 0
            }

            $result = Get-PurviewEntraRole -Name '*admin*' -AssignedOnly
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Global administrator'
            $result[0].TemplateId | Should -Be '62e90394-69f5-4237-9190-012177145e10'
            $result[0].MemberCount | Should -Be 2
            $result[0].MemberNames | Should -Contain 'SecAdmin'
            $result[0].Members[0].UserId | Should -Be 'user-1'
            $result[0].IsAssigned | Should -BeTrue
        }
    }

    It 'skips null Entra members while retaining unassigned roles' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EntraRole' }
            Mock Invoke-PurviewRegisteredRoute {
                @{
                    data = @{
                        CurrentPage = @(
                            @{ Name = 'Null users'; Users = $null }
                            @{ Name = 'Empty users'; Users = @() }
                            @{ Name = 'Mixed users'; Users = @($null, @{ Id = 'user-1'; UserName = 'SecAdmin' }) }
                        )
                        MorePagesAvailable = $false
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewEntraRole' }

            $roles = @(Get-PurviewEntraRole)
            $roles | Should -HaveCount 3
            $roles.DisplayName | Should -Be @('Null users', 'Empty users', 'Mixed users')
            foreach ($role in $roles[0..1]) {
                $role.IsAssigned | Should -BeFalse
                $role.MemberCount | Should -Be 0
                $role.MemberNames | Should -HaveCount 0
                $role.Members | Should -HaveCount 0
            }
            $roles[2].IsAssigned | Should -BeTrue
            $roles[2].MemberCount | Should -Be 1
            $roles[2].MemberNames | Should -Be @('SecAdmin')
            $roles[2].Members.UserId | Should -Be 'user-1'
        }
    }

    It 'rejects repeated Microsoft Entra role paging contexts' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'purviewaadpermissions@scc'
                }
            } -ParameterFilter { $Page -eq 'EntraRole' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    data = [pscustomobject]@{
                        CurrentPage        = @()
                        MorePagesAvailable = $true
                        PagingContext      = [pscustomobject]@{
                            ContinuationToken = 'page-2'
                        }
                    }
                }
            } -ParameterFilter { $Name -eq 'GetPurviewEntraRole' }

            { Get-PurviewEntraRole } | Should -Throw '*paging failed on page 2*'
        }
    }

    It 'returns administrative units with paging and admin-friendly filters' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'administrativeUnit@permission'
                }
            } -ParameterFilter { $Page -eq 'AdministrativeUnit' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id                           = 'au-1'
                            displayName                  = 'APAC'
                            description                  = 'Asia Pacific'
                            isMemberManagementRestricted = $false
                            membershipType               = 'Assigned'
                            membershipRule               = $null
                            membershipRuleProcessingState = $null
                            visibility                   = 'Public'
                            deletedDateTime              = $null
                        }
                    )
                    '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/directory/administrativeUnits?$skiptoken=page-2'
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewAdministrativeUnit' -and
                $Headers['x-clientpage'] -eq 'administrativeUnit@permission'
            }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id                           = 'au-2'
                            displayName                  = 'Restricted Admin Unit'
                            description                  = $null
                            isMemberManagementRestricted = $true
                            membershipType               = 'Dynamic'
                            membershipRule               = '(user.country -eq "US")'
                            membershipRuleProcessingState = 'On'
                            visibility                   = $null
                            deletedDateTime              = '2025-05-01T00:00:00Z'
                        }
                    )
                }
            } -ParameterFilter {
                $Uri -eq 'https://purview.microsoft.com/apiproxy/msgraph/v1.0/directory/administrativeUnits?$skiptoken=page-2' -and
                $Headers['x-clientpage'] -eq 'administrativeUnit@permission'
            }

            $result = Get-PurviewAdministrativeUnit -Name '*Admin*' -RestrictedOnly
            $result | Should -HaveCount 1
            $result[0].DisplayName | Should -Be 'Restricted Admin Unit'
            $result[0].MembershipType | Should -Be 'Dynamic'
            $result[0].DeletedDateTime | Should -Be ([datetime]'2025-05-01T00:00:00Z')
            $result[0].Raw.id | Should -Be 'au-2'
        }
    }

    It 'filters administrative units by exact id' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'administrativeUnit@permission'
                }
            } -ParameterFilter { $Page -eq 'AdministrativeUnit' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{
                            id                           = 'au-1'
                            displayName                  = 'APAC'
                            description                  = $null
                            isMemberManagementRestricted = $false
                            membershipType               = 'Assigned'
                        },
                        [pscustomobject]@{
                            id                           = 'au-2'
                            displayName                  = 'EMEA'
                            description                  = $null
                            isMemberManagementRestricted = $false
                            membershipType               = 'Assigned'
                        }
                    )
                }
            } -ParameterFilter { $Name -eq 'GetPurviewAdministrativeUnit' }

            $result = Get-PurviewAdministrativeUnit -Id 'au-2'
            $result | Should -HaveCount 1
            $result[0].Id | Should -Be 'au-2'
            $result[0].DisplayName | Should -Be 'EMEA'
        }
    }

    It 'returns the administrative unit permission probe result through the administrative-unit page header' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'administrativeUnit@permission'
                }
            } -ParameterFilter { $Page -eq 'AdministrativeUnit' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    method      = 'POST'
                    path        = '/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes'
                    contentType = 'application/json'
                    body        = [pscustomobject]@{
                        Version             = '1'
                        ScopePermissionInfo = [pscustomobject]@{
                            ScopeResourceType = 'Geo'
                        }
                    }
                }
            } -ParameterFilter { $Name -eq 'TestPurviewRoleGroupPermission' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    Permission       = 'microsoft.compliance/AdministrativeUnitExtension/Get'
                    Allowed          = $true
                    BlockReason      = $null
                    ScopeInfos       = @()
                    RestrictionInfos = @()
                }
            } -ParameterFilter {
                $Path -eq '/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Headers['x-clientpage'] -eq 'administrativeUnit@permission' -and
                $Body.ScopePermissionInfo.Permission -eq 'microsoft.compliance/AdministrativeUnitExtension/Get'
            }

            $result = Test-PurviewAdministrativeUnitPermission
            $result.Permission | Should -Be 'microsoft.compliance/AdministrativeUnitExtension/Get'
            $result.ScopeResourceType | Should -Be 'Geo'
            $result.Allowed | Should -BeTrue
        }
    }

    It 'returns shaped adaptive scope records through the adaptive-scope page header' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'adaptivescope@permission'
                }
            } -ParameterFilter { $Page -eq 'AdaptiveScope' }

            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    DataType   = 'AdaptiveScope'
                    ResultCode = 'Success'
                    ResultData = @(
                        [pscustomobject]@{
                            Name                    = 'Pilot Users'
                            LocationType            = 'User'
                            RawQuery                = "Department -eq 'Research'"
                            IsRawQueryEnabled       = $true
                            IsImplicitAdaptiveScope = $false
                            AdministrativeUnit      = '00000000-0000-0000-0000-000000000000'
                            ReadOnly                = $false
                            ImmutableId             = '11111111-1111-1111-1111-111111111111'
                            Disabled                = $false
                            Mode                    = 'Enforce'
                            Comment                 = 'Pilot research users.'
                            CreatedBy               = 'SecAdmin'
                            LastModifiedBy          = 'SecAdmin'
                            Guid                    = '11111111-1111-1111-1111-111111111111'
                            Identity                = 'tenant/Pilot Users'
                            Id                      = 'tenant/Pilot Users'
                            IsValid                 = $true
                            WhenChangedUTC          = '2026-05-31T07:52:38Z'
                            WhenCreatedUTC          = '2026-05-31T07:50:11Z'
                        },
                        [pscustomobject]@{
                            Name             = 'Pending Users'
                            LocationType     = 'User'
                            FilterConditions = "Department -eq 'Pending'"
                            ImmutableId      = '22222222-2222-2222-2222-222222222222'
                            Disabled         = $true
                            Mode             = 'PendingDeletion'
                            Guid             = '22222222-2222-2222-2222-222222222222'
                            Identity         = 'tenant/Pending Users'
                            Id               = 'tenant/Pending Users'
                            IsValid          = $true
                        }
                    )
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewAdaptiveScope' -and
                $Headers['x-clientpage'] -eq 'adaptivescope@permission'
            }

            $result = Get-PurviewAdaptiveScope -Name 'Pilot*' -Mode 'Enforce'
            $result | Should -HaveCount 1
            $result[0].ScopeId | Should -Be '11111111-1111-1111-1111-111111111111'
            $result[0].Query | Should -Be "Department -eq 'Research'"
            $result[0].Description | Should -Be 'Pilot research users.'
            $result[0].CreatedDateTime | Should -Be ([datetime]'2026-05-31T07:50:11Z')

            $disabled = Get-PurviewAdaptiveScope -DisabledOnly
            $disabled | Should -HaveCount 1
            $disabled[0].Name | Should -Be 'Pending Users'
        }
    }

    It 'creates adaptive scopes through New-AdaptiveScope' {
        InModuleScope PurviewInternals {
            $script:lastAdaptiveScopeMutation = $null

            Mock Invoke-PurviewAdminApiCommand {
                $script:lastAdaptiveScopeMutation = [pscustomobject]@{
                    CmdletName        = $CmdletName
                    RefererPath       = $RefererPath
                    ClientPage        = $ClientPage
                    Parameters        = $Parameters
                    AdditionalHeaders = $AdditionalHeaders
                }

                [pscustomobject]@{}
            }

            Mock Get-PurviewAdaptiveScope {
                @(
                    [pscustomobject]@{
                        Name        = 'Pilot Users'
                        DisplayName = 'Pilot Users'
                        ScopeId     = '11111111-1111-1111-1111-111111111111'
                    }
                )
            }

            $result = New-PurviewAdaptiveScope -Name 'Pilot Users' -Description 'Pilot research users.' -RawQuery "Department -eq 'Research'" -PassThru -Confirm:$false

            $result.ScopeId | Should -Be '11111111-1111-1111-1111-111111111111'
            $script:lastAdaptiveScopeMutation.CmdletName | Should -Be 'New-AdaptiveScope'
            $script:lastAdaptiveScopeMutation.RefererPath | Should -Be '/settings/adaptivescope'
            $script:lastAdaptiveScopeMutation.ClientPage | Should -Be 'adaptivescope@permission'
            $script:lastAdaptiveScopeMutation.Parameters.LocationType | Should -Be 'User'
            $script:lastAdaptiveScopeMutation.Parameters.Comment | Should -Be 'Pilot research users.'
            $script:lastAdaptiveScopeMutation.AdditionalHeaders['x-servicetype'] | Should -Be 'Ucc'
        }
    }

    It 'removes adaptive scopes through Remove-AdaptiveScope using the resolved scope name' {
        InModuleScope PurviewInternals {
            $script:lastAdaptiveScopeRemoval = $null

            Mock Get-PurviewAdaptiveScope {
                @(
                    [pscustomobject]@{
                        Name        = 'Pilot Users'
                        DisplayName = 'Pilot Users'
                        ScopeId     = '11111111-1111-1111-1111-111111111111'
                        Guid        = '11111111-1111-1111-1111-111111111111'
                        ImmutableId = '11111111-1111-1111-1111-111111111111'
                        Identity    = 'tenant/Pilot Users'
                    }
                )
            }

            Mock Invoke-PurviewAdminApiCommand {
                $script:lastAdaptiveScopeRemoval = [pscustomobject]@{
                    CmdletName = $CmdletName
                    Parameters = $Parameters
                }

                [pscustomobject]@{}
            }

            Remove-PurviewAdaptiveScope -Identity '11111111-1111-1111-1111-111111111111' -Confirm:$false

            $script:lastAdaptiveScopeRemoval.CmdletName | Should -Be 'Remove-AdaptiveScope'
            $script:lastAdaptiveScopeRemoval.Parameters.Identity | Should -Be 'Pilot Users'
        }
    }

    It 'returns the live-backed adaptive scope permission probe' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader {
                @{
                    'x-clientpage' = 'adaptivescope@permission'
                }
            } -ParameterFilter { $Page -eq 'AdaptiveScope' }

            Mock Get-PurviewRegisteredRoute {
                [pscustomobject]@{
                    path        = '/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes'
                    method      = 'POST'
                    contentType = 'application/json'
                    body = [pscustomobject]@{
                        Version             = '1'
                        ScopePermissionInfo = [pscustomobject]@{
                            ScopeResourceType = 'Geo'
                        }
                    }
                }
            } -ParameterFilter { $Name -eq 'TestPurviewRoleGroupPermission' }

            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{
                    Permission       = 'microsoft.compliance/AdaptiveScope/Get'
                    Allowed          = $true
                    BlockReason      = $null
                    ScopeInfos       = @([pscustomobject]@{ Scope = 'Global' })
                    RestrictionInfos = @()
                }
            } -ParameterFilter {
                $Path -eq '/gws/ComplianceAuthServer/v1.0/IsAllowedPermissionWithScopes' -and
                $Method -eq 'POST' -and
                $ContentType -eq 'application/json' -and
                $Headers['x-clientpage'] -eq 'adaptivescope@permission'
            }

            $result = Test-PurviewAdaptiveScopePermission
            $result.Permission | Should -Be 'microsoft.compliance/AdaptiveScope/Get'
            $result.ScopeResourceType | Should -Be 'Geo'
            $result.Allowed | Should -BeTrue
            $result.ScopeInfos | Should -HaveCount 1
        }
    }

    It 'returns Purview for AI settings through the registry-backed stable route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    enabled = $true
                }
            } -ParameterFilter { $Name -eq 'GetPurviewForAISetting' -and -not $AllowUnstable }

            $result = Get-PurviewForAISetting
            $result.enabled | Should -BeTrue
        }
    }

    It 'returns the AI baseline summary through the registry-backed stable route' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    secureScore = 88
                }
            } -ParameterFilter { $Name -eq 'GetAIBaselineSummary' -and -not $AllowUnstable }

            $result = Get-PurviewAIBaselineSummary
            $result.secureScore | Should -Be 88
        }
    }

    It 'returns grouped AI recommendations through the registry-backed stable routes' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                switch ($Name) {
                    'GetPurviewForAIOversharingRecommendation' {
                        return [pscustomobject]@{
                            scenario = 'Oversharing'
                        }
                    }
                    'GetPurviewForAIComplianceRecommendation' {
                        return [pscustomobject]@{
                            scenario = 'Compliance'
                        }
                    }
                    'GetPurviewForAIDataLeakRecommendation' {
                        return [pscustomobject]@{
                            scenario = 'DataLeak'
                        }
                    }
                }
            } -ParameterFilter {
                -not $AllowUnstable -and
                $PlaceholderValues.ContainsKey('EncodedRecommendationStartTime') -and
                $PlaceholderValues.ContainsKey('EncodedRecommendationEndTime')
            }

            $result = Get-PurviewAIRecommendation -StartTime ([datetime]'2026-05-01T00:00:00Z') -EndTime ([datetime]'2026-06-01T00:00:00Z')
            $result.Oversharing.scenario | Should -Be 'Oversharing'
            $result.Compliance.scenario | Should -Be 'Compliance'
            $result.DataLeak.scenario | Should -Be 'DataLeak'
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 3 -Exactly -Scope It
        }
    }

    It 'returns a single AI recommendation scenario when requested' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    scenario = 'Compliance'
                }
            } -ParameterFilter {
                $Name -eq 'GetPurviewForAIComplianceRecommendation' -and
                -not $AllowUnstable -and
                $PlaceholderValues.ContainsKey('EncodedPurviewForAIComplianceFilter')
            }

            $result = Get-PurviewAIRecommendation -Scenario Compliance
            $result.scenario | Should -Be 'Compliance'
        }
    }

    It 'rejects invalid AI recommendation time windows' {
        InModuleScope PurviewInternals {
            { Get-PurviewAIRecommendation -StartTime ([datetime]'2026-06-01T00:00:00Z') -EndTime ([datetime]'2026-06-01T00:00:00Z') } | Should -Throw '*StartTime must be earlier than EndTime*'
        }
    }
}

Describe 'DataInsights getters' {
    Context 'Get-Purview<Resource>' -ForEach @(
        @{ Resource = 'AppRetentionPolicy'; Route = 'GetAppRetentionPolicy' }
        @{ Resource = 'AutoSensitivityLabelPolicy'; Route = 'GetAutoSensitivityLabelPolicy' }
        @{ Resource = 'DlpCompliancePolicy'; Route = 'GetDlpCompliancePolicy' }
        @{ Resource = 'DlpComplianceRule'; Route = 'GetDlpComplianceRule' }
        @{ Resource = 'DlpEdmSchema'; Route = 'GetDlpEdmSchemas' }
        @{ Resource = 'DlpSensitiveInformationType'; Route = 'GetDlpSensitiveInformationType' }
        @{ Resource = 'ForAISetting'; Route = 'GetPurviewForAISetting' }
        @{ Resource = 'InsiderRiskPolicy'; Route = 'GetInsiderRiskPolicy' }
        @{ Resource = 'MipSavedQuery'; Route = 'GetMipSavedQueries' }
        @{ Resource = 'RetentionLabel'; Route = 'GetRetentionLabel' }
        @{ Resource = 'RetentionPolicy'; Route = 'GetRetentionPolicy' }
        @{ Resource = 'SensitivityLabel'; Route = 'GetSensitivityLabel' }
        @{ Resource = 'SensitivityLabelPolicy'; Route = 'GetSensitivityLabelPolicy' }
    ) {
        BeforeEach {
            Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
            if ($Resource -eq 'MipSavedQuery') {
                Mock Invoke-PurviewPageRequest -ModuleName PurviewInternals { $envelope }
            }
            else {
                Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $envelope }
            }
        }

        It 'streams <Count> record(s) and preserves the envelope with Raw' -ForEach @(
            @{ Count = 0 }
            @{ Count = 1 }
            @{ Count = 2 }
        ) {
            $getter = "Get-Purview$Resource"
            $tenant = '11111111-1111-1111-1111-111111111111'
            $records = @(
                for ($index = 1; $index -le $Count; $index++) {
                    [pscustomobject]@{ Name = "Record $index" }
                }
            )
            $envelope = [pscustomobject]@{
                TotalResultCount = 12
                LastPage = $false
                WaterMark = 'fixture'
                ErrorData = [pscustomobject]@{ ErrorMessage = ' ' }
                ResultData = $records
            }

            $result = @(& $getter -TenantId $tenant)
            $result | Should -HaveCount $Count
            for ($index = 0; $index -lt $Count; $index++) {
                [object]::ReferenceEquals($result[$index], $records[$index]) | Should -BeTrue
            }

            $raw = @(& $getter -TenantId $tenant -Raw)
            $raw | Should -HaveCount 1
            [object]::ReferenceEquals($raw[0], $envelope) | Should -BeTrue
            if ($Resource -eq 'MipSavedQuery') {
                Should -Invoke Invoke-PurviewPageRequest -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
                    $ContentExplorer -and $PreserveJsonArray -and $Method -ceq 'Get' -and $Path.EndsWith("&tenantId=$tenant")
                }
            }
            else {
                Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
                    $Name -eq $Route -and $TenantId -eq $tenant
                }
            }
        }

        It 'sanitizes a service error and exposes it only with Raw' {
            $getter = "Get-Purview$Resource"
            $tenant = '11111111-1111-1111-1111-111111111111'
            $envelope = [pscustomobject]@{
                ErrorData = [pscustomobject]@{ ErrorMessage = 'private-service-message' }
                ResultData = @([pscustomobject]@{ Name = 'Record 1' })
            }

            $failure = { & $getter -TenantId $tenant } | Should -Throw "*Purview DataInsights reported an error for '$Route'*" -PassThru
            ($failure | Out-String) | Should -Not -Match 'private-service-message'
            (& $getter -TenantId $tenant -Raw).ErrorData.ErrorMessage | Should -BeExactly $envelope.ErrorData.ErrorMessage
        }
    }

    It 'streams bare arrays and preserves their shape with Raw' {
        InModuleScope PurviewInternals {
            $records = @([pscustomobject]@{ Name = 'First' }, [pscustomobject]@{ Name = 'Second' })
            $result = @(Resolve-PurviewDataInsightsResult -Response $records)
            $result | Should -HaveCount 2
            $result.Name | Should -Be @('First', 'Second')
            $raw = @(Resolve-PurviewDataInsightsResult -Response $records -Raw)
            $raw | Should -HaveCount 1
            [object]::ReferenceEquals($raw[0], $records) | Should -BeTrue
        }
    }

    It 'keeps singleton objects and leaves string records intact' {
        InModuleScope PurviewInternals {
            $record = [pscustomobject]@{ Name = 'First' }
            $result = Resolve-PurviewDataInsightsResult -Response ([pscustomobject]@{ ResultData = $record })
            [object]::ReferenceEquals($result, $record) | Should -BeTrue
            $result = Resolve-PurviewDataInsightsResult -Response $record
            [object]::ReferenceEquals($result, $record) | Should -BeTrue

            $json = '{"Name":"First"}'
            Resolve-PurviewDataInsightsResult -Response ([pscustomobject]@{ ResultData = $json }) | Should -BeExactly $json
            @(Resolve-PurviewDataInsightsResult -Response $null) | Should -HaveCount 0
            @(Resolve-PurviewDataInsightsResult -Response $null -Raw) | Should -HaveCount 1
            Resolve-PurviewDataInsightsResult -Response $null -Raw | Should -BeNullOrEmpty
        }
    }
}

Describe 'DataInsights dictionary envelopes' {
    It 'streams dictionary entries under <CollectionKey>' -ForEach @(
        @{ CollectionKey = 'ResultData' }
        @{ CollectionKey = 'value' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ CollectionKey = $CollectionKey } {
            $records = @([pscustomobject]@{ Name = 'First' }, [pscustomobject]@{ Name = 'Second' })
            $response = [ordered]@{ $CollectionKey = $records; ErrorData = @{ ErrorMessage = ' ' } }
            $result = @(Resolve-PurviewDataInsightsResult -Response $response)
            $result | Should -HaveCount 2
            $result.Name | Should -Be @('First', 'Second')
            [object]::ReferenceEquals((Resolve-PurviewDataInsightsResult -Response $response -Raw), $response) |
                Should -BeTrue
        }
    }

    It 'sanitizes a dictionary error before emitting records' {
        InModuleScope PurviewInternals {
            $response = @{ ResultData = @('First'); ErrorData = @{ ErrorMessage = 'private-service-message' } }
            $failure = { Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'Fixture' } |
                Should -Throw '*Purview DataInsights reported an error for ''Fixture''*' -PassThru
            ($failure | Out-String) | Should -Not -Match 'private-service-message'
        }
    }

    It 'gives a null ResultData key precedence over value' {
        InModuleScope PurviewInternals {
            @(Resolve-PurviewDataInsightsResult -Response @{ ResultData = $null; value = @('First') }) |
                Should -HaveCount 0
        }
    }
}

Describe 'DataInsights top-level JSON through the registered transport' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousDataInsightsSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        }
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        Mock Invoke-PurviewSessionWebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = $FixtureJson
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousDataInsightsSession
            Remove-Variable previousDataInsightsSession -Scope Script
        }
    }

    It 'preserves the exact policy timestamp for both typed and raw DLP reads' {
        $FixtureJson = '{"ResultData":[{"WhenChangedUTC":"2026-01-02T03:04:05.1200000Z","EndpointDlpGlobalSettingsPsws":[]}]}'
        $typed = Get-PurviewDlpSetting -TenantId 'tenant-test'
        $raw = Get-PurviewDlpSetting -TenantId 'tenant-test' -Raw
        foreach ($record in $typed.RawPolicyConfig, $raw.ResultData[0]) {
            $record.WhenChangedUTC | Should -BeOfType ([string])
            $record.WhenChangedUTC | Should -BeExactly '2026-01-02T03:04:05.1200000Z'
        }
        Should -Invoke Invoke-PurviewSessionWebRequest -ModuleName PurviewInternals -Exactly -Times 2
    }

    Context '<Getter>' -ForEach @(
        @{ Getter = 'Get-PurviewRetentionLabel' }
        @{ Getter = 'Get-PurviewMipSavedQuery' }
    ) {
        It 'preserves <FixtureJson> in Raw and streams the records by default' -ForEach @(
            @{ FixtureJson = '[]'; IsArray = $true; Count = 0 }
            @{ FixtureJson = '[{"Name":"A"}]'; IsArray = $true; Count = 1 }
            @{ FixtureJson = '[{"Name":"A","value":42}]'; IsArray = $true; Count = 1 }
            @{ FixtureJson = 'null'; IsArray = $false; Count = 0 }
        ) {
            $tenant = '11111111-1111-1111-1111-111111111111'
            $raw = & $Getter -TenantId $tenant -Raw
            ($raw -is [array]) | Should -Be $IsArray
            ConvertTo-Json -InputObject $raw -Depth 10 -Compress | Should -BeExactly $FixtureJson

            $rawStream = @(& $Getter -TenantId $tenant -Raw)
            $rawStream | Should -HaveCount 1
            ($rawStream[0] -is [array]) | Should -Be $IsArray
            ConvertTo-Json -InputObject $rawStream[0] -Depth 10 -Compress | Should -BeExactly $FixtureJson

            $records = @(& $Getter -TenantId $tenant)
            $records | Should -HaveCount $Count
            if ($Count -gt 0) {
                $records[0].Name | Should -BeExactly 'A'
                ConvertTo-Json -InputObject $records -Depth 10 -Compress | Should -BeExactly $FixtureJson
            }
            Should -Invoke Invoke-PurviewSessionWebRequest -ModuleName PurviewInternals -Exactly -Times 3
        }
    }
}
