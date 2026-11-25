Describe 'Purview audit pagination' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:auditRequestTokens = [System.Collections.Generic.List[string]]::new()
            Mock Get-PurviewAuditPageHeader { @{ 'x-clientpage' = 'auditsearch@auditlogsearch' } }
            Mock Invoke-PurviewRegisteredRoute {
                $script:auditRequestTokens.Add([string]$Headers['x-ms-continuationtoken'])
                $pageNumber = $script:auditRequestTokens.Count - 1
                [pscustomobject]@{
                    pageResult = @([pscustomobject]@{
                        Id = "audit-$pageNumber"
                        Operation = if ($pageNumber -eq 0) { 'FileAccessed' } else { 'FileModified' }
                        Workload = 'SharePoint'
                        UserId = "user-$pageNumber"
                        CreationTime = "2026-10-30T0${pageNumber}:00:00Z"
                    })
                    continuationToken = if ($pageNumber -eq 0) { 'opaque+/=Token' } else { $null }
                    totalCount = 2
                    pageNumber = $pageNumber
                    totalPages = 2
                    pageSize = 150
                    currentPageResultCount = 1
                    resultIndexOffset = $pageNumber
                    auditSearchRequestMetadata = [pscustomobject]@{ Status = 'Completed' }
                }
            }
        }
    }

    It 'preserves the default single-page envelope' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewAuditSearchResult
            $result.RecordCount | Should -Be 1
            $result.HasMorePages | Should -BeTrue
            $result.ContinuationToken | Should -BeExactly 'opaque+/=Token'
            $result.Raw.pageNumber | Should -Be 0
            ,$result.Records | Should -BeOfType [object[]]
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'GetAuditLogSearch' -and $Headers['x-clientpage'] -eq 'auditsearch@auditlogsearch'
            }
            $script:auditRequestTokens.ToArray() | Should -Be @('')
        }
    }

    It 'passes a resume token unchanged in the continuation header' {
        InModuleScope PurviewInternals {
            $null = Get-PurviewAuditSearchResult -ContinuationToken 'resume+/=Token' -TenantId 'test-tenant'
            $script:auditRequestTokens.ToArray() | Should -Be @('resume+/=Token')
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 1 -Exactly -ParameterFilter { $TenantId -eq 'test-tenant' }
        }
    }

    It 'preserves positional tenant binding for existing result and summary calls' {
        InModuleScope PurviewInternals {
            $null = Get-PurviewAuditSearchResult 'test-tenant'
            $null = Get-PurviewAuditSearchSummary 'test-tenant'
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 2 -Exactly -ParameterFilter {
                $TenantId -eq 'test-tenant' -and $Headers['x-ms-continuationtoken'] -eq ''
            }
        }
    }

    It 'combines records while keeping the final page metadata and all raw responses' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewAuditSearchResult -All
            $result.RecordCount | Should -Be 2
            $result.Records.Id | Should -Be @('audit-0', 'audit-1')
            $result.TotalCount | Should -Be 2
            $result.PageNumber | Should -Be 1
            $result.CurrentPageResultCount | Should -Be 1
            $result.ResultIndexOffset | Should -Be 1
            $result.HasMorePages | Should -BeFalse
            $result.Raw | Should -HaveCount 2
            $script:auditRequestTokens.ToArray() | Should -Be @('', 'opaque+/=Token')
        }
    }

    It 'keeps Raw as an array for a single all-page response' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ pageResult = @(); continuationToken = $null } }
            $result = Get-PurviewAuditSearchResult -All
            $result.RecordCount | Should -Be 0
            ,$result.Raw | Should -BeOfType [object[]]
            $result.Raw | Should -HaveCount 1
            $result.Records.Count | Should -Be 0
        }
    }

    It 'does not count a null pageResult as one record' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ pageResult = $null; continuationToken = $null } }
            $result = Get-PurviewAuditSearchResult
            $result.RecordCount | Should -Be 0
            $result.Records.Count | Should -Be 0
        }
    }

    It 'continues across an empty page when a continuation token exists' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                $script:auditRequestTokens.Add([string]$Headers['x-ms-continuationtoken'])
                [pscustomobject]@{
                    pageResult = if ($script:auditRequestTokens.Count -eq 1) { @() } else { @([pscustomobject]@{ Id = 'audit-1' }) }
                    continuationToken = if ($script:auditRequestTokens.Count -eq 1) { 'next' } else { $null }
                }
            }
            $result = Get-PurviewAuditSearchResult -All
            $result.RecordCount | Should -Be 1
            $result.Raw | Should -HaveCount 2
        }
    }

    It 'stops repeated continuation tokens instead of looping or returning partial success' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ pageResult = @(); continuationToken = 'repeated' }
            }
            { Get-PurviewAuditSearchResult -All } | Should -Throw '*repeated continuation token*'
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 2 -Exactly
        }
    }

    It 'detects a token cycle back to the supplied resume token' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ pageResult = @(); continuationToken = 'resume' }
            }
            { Get-PurviewAuditSearchResult -All -ContinuationToken 'resume' } | Should -Throw '*repeated continuation token*'
            Should -Invoke Invoke-PurviewRegisteredRoute -Times 1 -Exactly
        }
    }

    It 'rejects unexpected response envelopes' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ error = 'unexpected' } }
            { Get-PurviewAuditSearchResult -All } | Should -Throw '*expected pageResult envelope*'
        }
    }

    It 'propagates a later-page error without emitting partial results' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewRegisteredRoute {
                $script:auditRequestTokens.Add([string]$Headers['x-ms-continuationtoken'])
                if ($script:auditRequestTokens.Count -eq 2) { throw 'Access denied on next page' }
                [pscustomobject]@{ pageResult = @([pscustomobject]@{ Id = 'audit-0' }); continuationToken = 'next' }
            }
            $script:partialResults = @()
            { Get-PurviewAuditSearchResult -All | ForEach-Object { $script:partialResults += $_ } } | Should -Throw '*Access denied*'
            $script:partialResults.Count | Should -Be 0
        }
    }

    It 'summarizes all retrieved audit pages' {
        $result = Get-PurviewAuditSearchSummary -All
        $result.RecordCount | Should -Be 2
        $result.UniqueOperationCount | Should -Be 2
        $result.UniqueUserCount | Should -Be 2
        $result.HasMorePages | Should -BeFalse
    }

    It 'calculates aggregate percentages across all pages' {
        $result = Get-PurviewAuditEventAggregate -All -By Operation
        $result | Should -HaveCount 2
        @($result | ForEach-Object { $_.Count }) | Should -Be @(1, 1)
        $result.Percentage | Should -Be @(50, 50)
    }

    It 'includes all pages in the overview without repeating config probes' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewAdminAuditLogConfig { [pscustomobject]@{ UnifiedAuditLogIngestionEnabled = $true } }
            Mock Get-PurviewAuditStatus { $true }
            $result = Get-PurviewAuditOverview -All
            $result.SearchResult.RecordCount | Should -Be 2
            $result.SearchSummary.UniqueOperationCount | Should -Be 2
            $result.SearchHasMorePages | Should -BeFalse
            Should -Invoke Get-PurviewAdminAuditLogConfig -Times 1 -Exactly
            Should -Invoke Get-PurviewAuditStatus -Times 1 -Exactly
        }
    }
}

Describe 'Purview device pagination' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:devicePageIndexes = [System.Collections.Generic.List[int]]::new()
            Mock Get-PurviewRegisteredRoute { [pscustomobject]@{ path = '/mtp/ndr/dlpmachines'; method = 'GET' } }
            Mock Get-PurviewDevicePageHeader { @{ 'x-clientpage' = 'Devices@wicd-cloud' } }
            Mock Invoke-PurviewProxyRequest {
                $pageIndex = [int]([regex]::Match($Path, 'pageIndex=(\d+)').Groups[1].Value)
                $script:devicePageIndexes.Add($pageIndex)
                if ($pageIndex -eq 1) {
                    [pscustomobject]@{ SenseMachineId = 'machine-1'; ComputerDnsName = 'device-1'; HealthStatus = 'Inactive'; OsPlatform = 'Windows11'; IsDlpEnabled = $false }
                    [pscustomobject]@{ SenseMachineId = 'machine-2'; ComputerDnsName = 'device-2'; HealthStatus = 'Inactive'; OsPlatform = 'Windows11'; IsDlpEnabled = $false }
                }
                elseif ($pageIndex -eq 2) {
                    [pscustomobject]@{ SenseMachineId = 'machine-3'; ComputerDnsName = 'device-3'; HealthStatus = 'Active'; OsPlatform = 'Windows11'; IsDlpEnabled = $true }
                }
            }
        }
    }

    It 'preserves single-page behavior by default' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewDevice -PageSize 2
            $result | Should -HaveCount 2
            $script:devicePageIndexes.ToArray() | Should -Be @(1)
        }
    }

    It 'retrieves all pages and stops after a short page' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewDevice -All -PageSize 2 -TenantId 'test-tenant'
            $result.Name | Should -Be @('device-1', 'device-2', 'device-3')
            $result.Raw.SenseMachineId | Should -Be @('machine-1', 'machine-2', 'machine-3')
            $script:devicePageIndexes.ToArray() | Should -Be @(1, 2)
            Should -Invoke Invoke-PurviewProxyRequest -Times 2 -Exactly -ParameterFilter {
                $TenantId -eq 'test-tenant' -and $Method -eq 'GET' -and $Path -like '*lookingBackInDays=30&pageSize=2*' -and
                $Headers['x-clientpage'] -eq 'Devices@wicd-cloud'
            }
        }
    }

    It 'does not stop when local filters exclude the entire first page' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewDevice -All -PageSize 2 -ActiveOnly -DlpEnabledOnly -Name 'device-*' -OsPlatform Windows11
            @($result).Count | Should -Be 1
            $result.Name | Should -Be 'device-3'
            $script:devicePageIndexes.ToArray() | Should -Be @(1, 2)
        }
    }

    It 'starts at the specified page index' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewDevice -All -PageSize 2 -PageIndex 2
            $result.Name | Should -Be 'device-3'
            $script:devicePageIndexes.ToArray() | Should -Be @(2)
        }
    }

    It 'retrieves an empty terminal page when the last data page was full' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                $script:devicePageIndexes.Add([int]([regex]::Match($Path, 'pageIndex=(\d+)').Groups[1].Value))
                if ($script:devicePageIndexes.Count -eq 1) {
                    [pscustomobject]@{ SenseMachineId = 'machine-1'; ComputerDnsName = 'device-1' }
                }
            }
            $result = Get-PurviewDevice -All -PageSize 1
            @($result).Count | Should -Be 1
            $script:devicePageIndexes.ToArray() | Should -Be @(1, 2)
        }
    }

    It 'returns no devices for an empty first page' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest { $null }
            @(Get-PurviewDevice -All).Count | Should -Be 0
            Should -Invoke Invoke-PurviewProxyRequest -Times 1 -Exactly
        }
    }

    It 'rejects repeated machines instead of looping or duplicating results' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{ SenseMachineId = 'machine-1'; ComputerDnsName = 'device-1' }
            }
            { Get-PurviewDevice -All -PageSize 1 } | Should -Throw '*repeated machine*'
            Should -Invoke Invoke-PurviewProxyRequest -Times 2 -Exactly
        }
    }

    It 'rejects unidentifiable records when retrieving all pages' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest { [pscustomobject]@{ ComputerDnsName = 'device-1' } }
            { Get-PurviewDevice -All } | Should -Throw '*no SenseMachineId*'
        }
    }

    It 'propagates later-page errors without emitting partial results' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                $script:devicePageIndexes.Add([int]([regex]::Match($Path, 'pageIndex=(\d+)').Groups[1].Value))
                if ($script:devicePageIndexes.Count -eq 2) { throw 'Next page unavailable' }
                [pscustomobject]@{ SenseMachineId = 'machine-1' }
            }
            $script:partialDevices = @()
            { Get-PurviewDevice -All -PageSize 1 | ForEach-Object { $script:partialDevices += $_ } } | Should -Throw '*Next page unavailable*'
            $script:partialDevices.Count | Should -Be 0
        }
    }

    It 'rejects invalid paging values before sending a request' {
        InModuleScope PurviewInternals {
            { Get-PurviewDevice -All -PageSize 0 } | Should -Throw
            { Get-PurviewDevice -All -PageIndex 0 } | Should -Throw
            { Get-PurviewDevice -All -PageSize -1 } | Should -Throw
            Should -Invoke Invoke-PurviewProxyRequest -Times 0 -Exactly
        }
    }

    It 'exposes live-observed diagnostic fields without treating a missing flag as false' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                [pscustomobject]@{ SenseMachineId = 'machine-1'; HasDlpACBandwidthExceeded = $true; DefenderMoCampVersion = '1.2.3.4' }
                [pscustomobject]@{ SenseMachineId = 'machine-2'; HasDlpACBandwidthExceeded = $false }
                [pscustomobject]@{ SenseMachineId = 'machine-3' }
            }
            $result = Get-PurviewDevice
            $result[0].HasDlpACBandwidthExceeded | Should -BeTrue
            $result[0].DefenderMoCampVersion | Should -Be '1.2.3.4'
            $result[1].HasDlpACBandwidthExceeded | Should -BeFalse
            $result[2].HasDlpACBandwidthExceeded | Should -BeNullOrEmpty
            $result[2].DefenderMoCampVersion | Should -BeNullOrEmpty
        }
    }

    It 'filters bandwidth-exceeded devices after retrieving every page' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewProxyRequest {
                $pageIndex = [int]([regex]::Match($Path, 'pageIndex=(\d+)').Groups[1].Value)
                $script:devicePageIndexes.Add($pageIndex)
                if ($pageIndex -eq 1) {
                    [pscustomobject]@{ SenseMachineId = 'machine-1'; HasDlpACBandwidthExceeded = $false }
                }
                elseif ($pageIndex -eq 2) {
                    [pscustomobject]@{ SenseMachineId = 'machine-2'; HasDlpACBandwidthExceeded = $true }
                }
            }
            $result = @(Get-PurviewDevice -All -PageSize 1 -BandwidthExceededOnly)
            $result.Count | Should -Be 1
            $result[0].SenseMachineId | Should -Be 'machine-2'
            $script:devicePageIndexes.ToArray() | Should -Be @(1, 2, 3)
        }
    }
}
