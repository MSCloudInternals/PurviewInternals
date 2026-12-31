Describe 'Strict policy result codes' {
    InModuleScope PurviewInternals {
        # Test each coercion boundary once, without building three reports per spelling.
        It 'rejects <Kind> as a success code' -ForEach @(
            @{ Kind = 'case folding'; Code = 'success' }
            @{ Kind = 'leading whitespace'; Code = ' Success' }
            @{ Kind = 'trailing newline'; Code = "Success`n" }
            @{ Kind = 'leading zero'; Code = '0200' }
            @{ Kind = 'explicit sign'; Code = '+200' }
            @{ Kind = 'decimal string'; Code = '200.0' }
            @{ Kind = 'unknown status'; Code = 'PartialContent' }
            @{ Kind = 'empty string'; Code = '' }
            @{ Kind = 'explicit null'; Code = $null }
            @{ Kind = 'boolean'; Code = $true }
            @{ Kind = 'floating point'; Code = 200.0 }
            @{ Kind = 'singleton array'; Code = @(200) }
            @{ Kind = 'other 2xx'; Code = 201 }
            @{ Kind = 'no-content row'; Code = '204' }
        ) {
            { Assert-PurviewPolicyCompletion -Payload @{ ResultCode = $Code } -Invalid 'Rejected code' } |
                Should -Throw 'Rejected code'
        }
    }
}

Describe 'Aggregate policy reports' {
    BeforeEach {
        $auto = @{ LastPage = $true; RecordCount = 2; TotalResultCount = -1L }
        $dlp = @{ LastPage = $true; RecordCount = 9; TotalResultCount = -1L }
        foreach ($inventory in $auto, $dlp) {
            $inventory.ResultData = foreach ($i in 1..$inventory.RecordCount) {
                $guid = '11111111-1111-1111-1111-11111111111' + $i
                $row = @{
                    Name = "Pilot $i"; Guid = $guid; ExchangeObjectId = $guid
                    Id = "policy-$i"; Identity = "policy-$i"; DistributionStatus = 'Pending'
                    Locations = @('private')
                }
                if ($inventory.RecordCount -eq 2) {
                    $row += @{
                        Mode = 'TestWithoutNotifications'; Enabled = $true; DistributionSyncStatus = 'Unknown'
                        TestModeStatus = $null; TestModeVerdict = $null; ItemsMatchedDuringTestMode = 0L
                        PendingItemsCount = 0; CompletedItemsCount = 0; FailedItemsCount = 0
                        CompletedItemsCountInInterval = 0; LastSimulationCompletionDate = $null
                        LastSimulationPolicyVersion = $null
                    }
                }
                else {
                    $row += @{
                        DistributionSyncStatus = 'Success'; SimulationStatus = $null; IsSimulationPolicy = ($i -eq 1)
                        ExpectedLocations = 0; CompletedLocations = 0; FailedLocations = 0
                        DistributionResults = $null; ErrorMetadata = $null; LastStatusUpdateTime = $null
                        MatchedItemsCount = $null; TotalItemsCount = $null
                    }
                }
                $row
            }
        }
        Mock Invoke-PurviewRegisteredRoute {
            if ($Name -eq 'GetAutoSensitivityLabelPolicy') { return $auto }
            if ($Name -eq 'GetDlpCompliancePolicy') { return $dlp }
            throw 'Unexpected route'
        } -ModuleName PurviewInternals
    }

    It 'preserves the auto-label status abbreviation' {
        $rows = @(Get-PurviewAutoSensitivityLabelPolicy -S)
        $rows.Count | Should -Be 2
        $rows[0].PSTypeNames[0] | Should -BeExactly 'PurviewPortal.AutoSensitivityLabelPolicyStatus'
    }

    It 'keeps independent reported values and uses only one inventory per report' {
        $labels = @(Get-PurviewAutoSensitivityLabelPolicy -Status -TenantId example)
        $labels.Count | Should -Be 2
        $labels[0].DistributionSyncStatus | Should -BeExactly Unknown
        $labels[0].Enabled | Should -BeTrue
        $labels[0].ItemsMatchedDuringTestMode | Should -BeOfType [long]
        $labels[0].PSObject.Properties.Name | Should -Contain TestModeVerdict
        $policies = @(Get-PurviewDlpCompliancePolicy -WithDiagnostics -TenantId example)
        $policies.Count | Should -Be 9
        @($policies | Where-Object IsSimulationPolicy).Count | Should -Be 1
        $policies[1].IsSimulationPolicy | Should -BeFalse
        $policies[1].DistributionStatus | Should -Be Pending
        $policies[1].DistributionSyncStatus | Should -Be Success
        $policies[1].FailedLocations | Should -Be 0
        $policies[1].ErrorMetadataAvailability | Should -BeExactly 'Null'
        ($policies + $labels | ConvertTo-Json) | Should -Not -Match 'private|policy-1'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter {
            $TenantId -eq 'example' -and $PreserveJsonArray
        }
    }

    It 'distinguishes omission, null, empty and populated diagnostics without leaking payloads' {
        $first = $dlp.ResultData[0]
        $first.Remove('MatchedItemsCount')
        $first.Remove('ErrorMetadata')
        $first.DistributionResults = @()
        $first.SimulationStatus = ''
        $dlp.ResultData[1].ErrorMetadata = @{ Detail = 'private' }
        $dlp.ResultData[1].DistributionResults = @('private')
        $dlp.ResultData[2].ErrorMetadata = [pscustomobject]@{}
        $dlp.ResultData[2].DistributionResults = @{}
        $rows = Get-PurviewDlpCompliancePolicy -WithDiagnostics
        $rows[0].PSObject.Properties.Name | Should -Not -Contain MatchedItemsCount
        $rows[0].PSObject.Properties.Name | Should -Contain TotalItemsCount
        ($null -eq $rows[0].TotalItemsCount) | Should -BeTrue
        $rows[0].SimulationStatus | Should -BeExactly ''
        $rows[0].ErrorMetadataAvailability | Should -BeExactly Absent
        $rows[0].DistributionResultsAvailability | Should -BeExactly Empty
        $rows[1].DistributionResultsAvailability | Should -BeExactly Present
        $rows[1].ErrorMetadataAvailability | Should -BeExactly Present
        $rows[2].ErrorMetadataAvailability | Should -BeExactly Empty
        $rows[2].DistributionResultsAvailability | Should -BeExactly Empty
        ($rows | ConvertTo-Json) | Should -Not -Match private
    }

    It 'treats only direct DLP row diagnostic fields as opaque in <Shape>' -ForEach @(
        @{ Shape = 'ResultData' }
        @{ Shape = 'value' }
        @{ Shape = 'array' }
    ) {
        $first = $dlp.ResultData[0]
        $first.ResultCode = 200
        $first.ErrorMetadata = @{ ErrorMessage = 'private' }
        $first.DistributionResults = @(@{ Errors = @('private') })
        $payload = $dlp.ResultData
        if ($Shape -ne 'array') { $payload = @{ $Shape = $payload } }
        Mock Invoke-PurviewRegisteredRoute { return ,$payload } -ModuleName PurviewInternals
        $rows = Get-PurviewDlpCompliancePolicy -WithDiagnostics
        $rows[0].ErrorMetadataAvailability | Should -BeExactly Present
        $rows[0].DistributionResultsAvailability | Should -BeExactly Present
        ($rows | ConvertTo-Json -Depth 8) | Should -Not -Match 'private'
        $first.ErrorMetadata.ErrorMessage | Should -BeExactly private
        $first.DistributionResults[0].Errors[0] | Should -BeExactly private
        $status = @(Get-PurviewDlpCompliancePolicy -Status)
        $status.Count | Should -Be 9
        $status[0].Name | Should -BeExactly 'Pilot 1'
        ($status | ConvertTo-Json -Depth 8) | Should -Not -Match 'private|ErrorMetadata|DistributionResults'
        { Get-PurviewDlpCompliancePolicy } | Should -Throw '*reported an error*'
        { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw '*reported an error*'
    }

    It 'still rejects <Location> errors outside opaque row fields' -ForEach @(
        @{ Location = 'envelope metadata' }
        @{ Location = 'envelope results' }
        @{ Location = 'nested envelope' }
        @{ Location = 'row error' }
        @{ Location = 'nested row' }
    ) {
        $problem = @{ ErrorMessage = 'private' }
        $last = $dlp.ResultData[-1]
        $last.ErrorMetadata = $problem
        switch ($Location) {
            'envelope metadata' { $dlp.ErrorMetadata = $problem }
            'envelope results' { $dlp.DistributionResults = @($problem) }
            'nested envelope' { $dlp.Other = @{ value = @(@{ ErrorMetadata = $problem }) } }
            'row error' { $last.ErrorData = $problem }
            'nested row' { $last.Other = @{ DistributionResults = @($problem) } }
        }
        $seen = [Collections.Generic.List[object]]::new()
        foreach ($view in 'WithDiagnostics', 'Status') {
            $options = @{ $view = $true }
            $failure = { Get-PurviewDlpCompliancePolicy @options -Identity 'Pilot 1' |
                ForEach-Object { $seen.Add($_) } } | Should -Throw -PassThru
            $seen.Count | Should -Be 0
            $failure.Exception.Message | Should -Match 'reported an error'
            $failure.Exception.Message | Should -Not -Match 'private'
        }
    }

    It 'matches braced policy GUIDs for <Command> with <Options>' -ForEach @(
        @{ Command = 'Get-PurviewAutoSensitivityLabelPolicy'; Options = @{ Status = $true } }
        @{ Command = 'Get-PurviewAutoSensitivityLabelPolicy'; Options = @{} }
        @{ Command = 'Get-PurviewDlpCompliancePolicy'; Options = @{ Status = $true } }
        @{ Command = 'Get-PurviewDlpCompliancePolicy'; Options = @{ WithDiagnostics = $true } }
    ) {
        $id = $auto.ResultData[0].Guid
        (& $Command @Options -Identity "{$id}").Name | Should -BeExactly 'Pilot 1'
        & $Command @Options -Identity '{aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa}' | Should -BeNullOrEmpty
        & $Command @Options -Identity ([guid]::Empty.ToString('B')) | Should -BeNullOrEmpty
    }

    It 'preserves raw and default auto inventory and existing DLP prefixes' {
        [object]::ReferenceEquals((Get-PurviewAutoSensitivityLabelPolicy -Raw), $auto) | Should -BeTrue
        [object]::ReferenceEquals((Get-PurviewAutoSensitivityLabelPolicy)[0], $auto.ResultData[0]) | Should -BeTrue
        (Get-PurviewAutoSensitivityLabelPolicy -Status -Identity POLICY-2).Name | Should -Be 'Pilot 2'
        (Get-PurviewDlpCompliancePolicy -WithDiagnostics -P POLICY-1 -Pi item -D:$false).Name | Should -Be 'Pilot 1'
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot*').Count | Should -Be 0
    }

    It 'preserves optional auto-label fields on object records with unknown counts' {
        $record = [pscustomobject]$auto.ResultData[0]
        $record.PSObject.Properties.Remove('TestModeVerdict')
        $record.TestModeStatus = ''
        $record.Enabled = $false
        $auto.ResultData = @($record)
        $auto.RecordCount = -1
        $row = Get-PurviewAutoSensitivityLabelPolicy -Status
        $row.PSObject.Properties.Name | Should -Not -Contain TestModeVerdict
        $row.TestModeStatus | Should -BeExactly ''
        $row.Enabled | Should -BeFalse
        $row.PSObject.Properties.Name | Should -Contain LastSimulationCompletionDate
        ($null -eq $row.LastSimulationCompletionDate) | Should -BeTrue
    }

    It 'rejects conflicts before I/O' {
        { Get-PurviewAutoSensitivityLabelPolicy -Status -Raw } | Should -Throw
        { Get-PurviewAutoSensitivityLabelPolicy -Identity Pilot -Raw } | Should -Throw
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Raw } | Should -Throw
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Summary } | Should -Throw
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Status } | Should -Throw
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 0
    }

    It 'accepts the observed Success envelope with omitted row codes and also accepts exact Success on rows' {
        $auto.ResultCode = 'Success'
        $dlp.ResultCode = 'Success'
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 2
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 9

        $auto.ResultData[-1].ResultCode = 'Success'
        $dlp.ResultData[-1].ResultCode = 'Success'
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 2
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 9
    }

    It 'accepts canonical success codes alongside omitted codes' {
        foreach ($inventory in $auto, $dlp) {
            $inventory.ResultStatus = 'Success'
            $inventory.ResultData[0].ResultStatus = 'Success'
            $inventory.ResultCode = '200'
            $inventory.ResultData[0].ResultCode = 200L
        }
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 2
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 9
    }

    It 'requires canonical 204 for a null ResultData envelope' {
        $payload = @{ ResultCode = '204'; ResultData = $null; RecordCount = 0; LastPage = $true }
        Mock Invoke-PurviewRegisteredRoute { $payload } -ModuleName PurviewInternals
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 0
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 0
        foreach ($code in '0204', '+204', '204 ', 204.0, 200) {
            $payload.ResultCode = $code
            { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw '*Invalid or incomplete*'
            { Get-PurviewDlpCompliancePolicy -WithDiagnostics } | Should -Throw '*Invalid or incomplete*'
        }
    }

    It 'rejects <Field> on the <Target> before even a filtered match escapes' -ForEach @(
        # Keep a wiring check on both paths. The shared validator owns the spelling/type cases.
        foreach ($target in 'response', 'row') {
            @{ Target = $target; Field = 'ResultCode'; Bad = '200 ' }
            @{ Target = $target; Field = 'ResultCode'; Bad = 204 }
            @{ Target = $target; Field = 'ResultStatus'; Bad = 'PartialSuccess' }
            @{ Target = $target; Field = 'HasMore'; Bad = $true }
            @{ Target = $target; Field = 'IsTruncated'; Bad = 'false' }
            @{ Target = $target; Field = 'ContinuationToken'; Bad = 'next' }
        }
        @{ Target = 'response'; Field = 'ResultCode'; Bad = 206 }
        @{ Target = 'row'; Field = 'ResultCode'; Bad = 500 }
        @{ Target = 'response'; Field = 'LastPage'; Bad = $null }
        @{ Target = 'response'; Field = 'RecordCount'; Bad = 1 }
        @{ Target = 'response'; Field = 'TotalCount'; Bad = 1 }
        @{ Target = 'response'; Field = '@odata.count'; Bad = 1 }
        @{ Target = 'response'; Field = 'NextLink'; Bad = 'private' }
        @{ Target = 'row'; Field = 'Guid'; Bad = '{11111111-1111-1111-1111-111111111111}' }
        @{ Target = 'row'; Field = 'ResultCode'; Bad = 'PartialContent' }
        @{ Target = 'row'; Field = 'LastPage'; Bad = $null }
        @{ Target = 'row'; Field = 'Mode'; Bad = @('private') }
    ) {
        foreach ($inventory in $dlp, $auto) {
            if ($Target -eq 'row') { $inventory.ResultData[-1].$Field = $Bad }
            else { $inventory.$Field = $Bad }
        }
        $seen = [Collections.Generic.List[object]]::new()
        { Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot 1' | ForEach-Object { $seen.Add($_) } } | Should -Throw
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot 1' | ForEach-Object { $seen.Add($_) } } | Should -Throw
        { Get-PurviewDlpCompliancePolicy -Status -Identity 'Pilot 1' | ForEach-Object { $seen.Add($_) } } | Should -Throw
        $seen.Count | Should -Be 0
    }

    It 'preserves valid report dates, their types and whitespace in states' {
        $auto.ResultData[0].TestModeStatus = '  '
        $dlp.ResultData[0].SimulationStatus = ' '
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw '*SimulationStatus*'
        foreach ($date in $null, '', '2024-02-29', '2024-02-29T13:45:06', '2024-02-29T13:45:06.1234567Z',
            '2024-02-29T13:45:06+05:30', [datetime]::new(2024, 2, 29),
            [datetimeoffset]::new(2024, 2, 29, 13, 45, 6, [timespan]::FromHours(-4))) {
            $auto.ResultData[0].LastSimulationCompletionDate = $date
            $dlp.ResultData[0].LastStatusUpdateTime = $date
            $label = Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot 1'
            $policy = Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot 1'
            $label.TestModeStatus | Should -BeExactly '  '
            $policy.SimulationStatus | Should -BeExactly ' '
            foreach ($actual in $label.LastSimulationCompletionDate, $policy.LastStatusUpdateTime) {
                [object]::Equals($actual, $date) | Should -BeTrue
                if ($date -is [datetimeoffset]) { $actual.Offset | Should -Be $date.Offset }
            }
        }
    }

    It 'rejects malformed dates in a later nonmatch without emitting rows or quoting input' {
        $seen = [Collections.Generic.List[object]]::new()
        foreach ($bad in "private`ntext", "2024-02-29T13:45:06Z`n", 'private', ' ', '02/29/2024',
            '2023-02-29', '2024-04-31T12:00:00Z', '2024-02-29T25:00:00Z', '2024-02-29T12:00:00+15:00') {
            $auto.ResultData[-1].LastSimulationCompletionDate = $bad
            $dlp.ResultData[-1].LastStatusUpdateTime = $bad
            $failure = { Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot 1' |
                ForEach-Object { $seen.Add($_) } } | Should -Throw -PassThru
            $failure.Exception.Message | Should -BeExactly "Invalid policy report field 'LastSimulationCompletionDate'."
            $failure = { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot 1' |
                ForEach-Object { $seen.Add($_) } } | Should -Throw -PassThru
            $failure.Exception.Message | Should -BeExactly "Invalid policy report field 'LastStatusUpdateTime'."
            $seen.Count | Should -Be 0
        }
    }

    It 'rejects unsafe characters in <Field> without echoing the value' -ForEach @(
        @{ Field = 'Name'; Bad = "private`rname" }
        @{ Field = 'Mode'; Bad = "private`tmode" }
        @{ Field = 'DistributionStatus'; Bad = "private`u{2028}status" }
        @{ Field = 'DistributionSyncStatus'; Bad = "private`u{2029}sync" }
    ) {
        $auto.ResultData[-1].$Field = $Bad
        $dlp.ResultData[-1].$Field = $Bad
        $seen = [Collections.Generic.List[object]]::new()
        foreach ($call in { Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot 1' },
            { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot 1' },
            { Get-PurviewDlpCompliancePolicy -Status -Identity 'Pilot 1' }) {
            $failure = { & $call | ForEach-Object { $seen.Add($_) } } | Should -Throw -PassThru
            $seen.Count | Should -Be 0
            $failure.Exception.Message | Should -Not -Match 'private'
        }
    }

    It 'rejects invalid count and flag types on nonmatching rows' {
        $auto.ResultData[1].CompletedItemsCount = 0.0
        $dlp.ResultData[1].IsSimulationPolicy = 'false'
        { Get-PurviewAutoSensitivityLabelPolicy -Status -Identity 'Pilot 1' } | Should -Throw '*CompletedItemsCount*'
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Pilot 1' } | Should -Throw '*IsSimulationPolicy*'
    }

    It 'accepts unknown counts on a clean 204 and sanitizes failures' {
        $response = [pscustomobject]@{
            ResultCode = 204; ResultData = $null; LastPage = $true
            RecordCount = -1; TotalResultCount = -1L; ErrorData = $null
        }
        Mock Invoke-PurviewRegisteredRoute { $response } -ModuleName PurviewInternals
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 0
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 0
        foreach ($code in 500, 204) {
            $response.ResultCode = $code
            $response.ErrorData = if ($code -eq 204) { @{ ErrorMessage = 'private' } }
            foreach ($call in { Get-PurviewAutoSensitivityLabelPolicy -Status },
                { Get-PurviewDlpCompliancePolicy -WithDiagnostics }) {
                $failure = $call | Should -Throw -PassThru
                $failure.Exception.Message | Should -Not -Match 'private'
            }
        }
    }

    It 'sanitizes transport exceptions for both projections' {
        Mock Invoke-PurviewRegisteredRoute { throw 'private' } -ModuleName PurviewInternals
        { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw 'Unable to retrieve auto-label policy status.'
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics } | Should -Throw 'Unable to retrieve DLP policy status.'
    }
}

Describe 'Policy report JSON transport' {
    BeforeEach {
        InModuleScope PurviewInternals {
            $script:previousReportSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
        }
        Mock Get-PurviewConnection -ModuleName PurviewInternals { [pscustomobject]@{ TenantId = 'fixture-tenant' } }
        Mock Test-PurviewConnectionRefreshRequired -ModuleName PurviewInternals { $false }
        $dateText = '2024-02-29T13:45:06.1234567+05:30'
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            [pscustomobject]@{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111",
                    "LastSimulationCompletionDate":"' + $dateText + '","LastStatusUpdateTime":"' + $dateText + '"}]}'
            }
        }
    }

    AfterEach {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession.Dispose()
            $script:purviewPortalSession = $script:previousReportSession
            Remove-Variable previousReportSession -Scope Script
        }
    }

    Context 'Auto-label test mode detail' {
        BeforeEach {
            InModuleScope PurviewInternals {
                $script:purviewPortalSession.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'fake%3Atoken', '/', 'purview.microsoft.com'))
            }
            $id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            $record = @{
                Name = 'Pilot'; Guid = $id; ExchangeObjectId = $id; Enabled = $false
                DistributionStatus = 'Error'; DistributionResults = @('{private-auto-distribution: detail}')
                TestModeStatus = 'Expired'; TestModeVerdict = $null; ItemsMatchedDuringTestMode = 0
                LastSimulationCompletionDate = $dateText; SimulationRuleMatchBlob = 'private-auto-blob'
            }
            $wire = @{ value = @($record); '@adminapi.warnings' = @() }
            $http = @{ Status = 200 }
            Mock Invoke-WebRequest -ModuleName PurviewInternals {
                $json = ConvertTo-Json -InputObject $wire -Compress -Depth 6
                if ($http.Duplicate) { $json = $json.Replace('"Expired"', '"Completed","TestModeStatus":"Expired"') }
                @{ StatusCode = $http.Status; Headers = @{ 'Content-Type' = 'application/json' }; Content = $json }
            }
        }

        It 'requests one Admin test result by GUID and projects only status fields' {
            $rows = @(Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity "{$id}" -TenantId override)
            $rows.Count | Should -Be 1
            $row = $rows[0]
            $row.PSTypeNames[0] | Should -BeExactly 'PurviewPortal.AutoSensitivityLabelPolicyStatus'
            $row.PSObject.Properties.Name | Should -Not -Contain SharePointScope
            $row.TestModeStatus | Should -BeExactly Expired
            $row.DistributionStatus | Should -BeExactly Error
            $row.PSObject.Properties.Name | Should -Not -Contain DistributionResults
            $row.Enabled | Should -BeFalse
            $row.ItemsMatchedDuringTestMode | Should -Be 0
            $row.PSObject.Properties.Name | Should -Contain TestModeVerdict
            $row.TestModeVerdict | Should -BeNullOrEmpty
            $row.LastSimulationCompletionDate | Should -BeExactly $dateText
            ($row | ConvertTo-Json) | Should -Not -Match 'private-auto|SimulationRuleMatchBlob'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $call = (ConvertFrom-Json -InputObject $Body -AsHashtable).CmdletInput
                $Method -eq 'Post' -and $Uri -like '*/admin/Beta/override/InvokeCommand' -and
                    $call.CmdletName -ceq 'Get-AutoSensitivityLabelPolicy' -and $call.Parameters.Count -eq 3 -and
                    $call.Parameters.Identity -ceq $id -and $call.Parameters.IncludeTestModeResults -is [bool] -and
                    $call.Parameters.IncludeTestModeResults -and $call.Parameters.DistributionDetail -is [bool] -and
                    $call.Parameters.DistributionDetail
            }
        }

        It 'keeps inventory error scanning strict for distribution results' {
            Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $wire }
            { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw '*could not be decoded*'
        }

        It 'resolves <case> locally with one detail read' -ForEach @(
            @{ Case = 'all sites'; Expected = 'IncludedByAll' }
            @{ Case = 'no sites'; Expected = 'NotIncluded' }
            @{ Case = 'explicit exception'; Expected = 'Excluded' }
            @{ Case = 'adaptive'; Expected = 'Unsupported' }
            @{ Case = 'missing exceptions'; Expected = 'Unknown' }
            @{ Case = 'wrong workload'; Expected = 'Unknown' }
        ) {
            $site = 'https://example.test/sites/private-site'
            $record.SharePointLocation = @(@{ Workload = 'SharePoint'; Name = 'All' })
            $record.SharePointLocationException = @()
            $record.SharePointAdaptiveScopes = @()
            switch ($Case) {
                'no sites' { $record.SharePointLocation = @() }
                'explicit exception' {
                    $record.SharePointLocationException = @(@{ Workload = 'SharePoint'; Name = "$site/" })
                    $record.Remove('SharePointLocation')
                }
                'adaptive' { $record.SharePointAdaptiveScopes = @('private-site') }
                'missing exceptions' { $record.Remove('SharePointLocationException') }
                'wrong workload' { $record.SharePointLocation[0].Workload = 'Exchange' }
            }
            $row = Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $id -TenantId fixture -SharePointSite $site
            $row.SharePointScope | Should -BeExactly $Expected
            $row.DistributionStatus | Should -BeExactly Error
            ($row | ConvertTo-Json) | Should -Not -Match 'private-site'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Body -notmatch 'private-site' -and $Uri -notmatch 'private-site' -and
                    ($Headers | ConvertTo-Json) -notmatch 'private-site'
            }
        }

        It 'matches an explicit site while preserving every detail field' {
            $record.SharePointLocation = @(@{ Workload = 'SharePoint'; Name = 'https://example.test/sites/Team/' })
            $record.SharePointLocationException = @()
            $record.SharePointAdaptiveScopes = @()
            $query = @{ AdminDetail = $true; Identity = $id; TenantId = 'fixture' }
            $plain = Get-PurviewAutoSensitivityLabelPolicy @query
            $scoped = Get-PurviewAutoSensitivityLabelPolicy @query -SharePointSite 'https://example.test/sites/team'
            $scoped.SharePointScope | Should -BeExactly IncludedExplicitly
            $scoped.PSObject.Properties.Name.Count | Should -Be ($plain.PSObject.Properties.Name.Count + 1)
            foreach ($field in $plain.PSObject.Properties.Name) {
                $scoped.PSObject.Properties.Name | Should -Contain $field
                [object]::Equals($plain.$field, $scoped.$field) | Should -BeTrue
            }
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
        }

        It 'discards the report when the session changes during site comparison' {
            Mock Resolve-PurviewPolicySharePointScope -ModuleName PurviewInternals {
                & (Get-Module PurviewInternals) {
                    $script:purviewPortalSession.Dispose()
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                }
                'IncludedByAll'
            }
            $query = @{ AdminDetail = $true; Identity = $id; TenantId = 'fixture'; SharePointSite = 'https://example.test' }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewAutoSensitivityLabelPolicy @query | ForEach-Object { $seen.Add($_) } } |
                Should -Throw 'Unable to verify auto-label policy test status*'
            $seen.Count | Should -Be 0
            InModuleScope PurviewInternals {
                $script:purviewPortalSession.Cookies.Count | Should -Be 0
            }
            Should -Invoke Resolve-PurviewPolicySharePointScope -ModuleName PurviewInternals -Times 1 -Exactly
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
        }

        It 'rejects invalid site options before dispatch' {
            { Get-PurviewAutoSensitivityLabelPolicy -SharePointSite https://example.test } | Should -Throw '*-SharePointSite requires*'
            { Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $id -SharePointSite 'https://example.test/*' } |
                Should -Throw '*-SharePointSite requires*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'keeps an explicit unknown status distinct from a missing property' {
            $record.TestModeStatus = $null
            $row = Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $id -TenantId fixture
            $row.PSObject.Properties.Name | Should -Contain TestModeStatus
            $row.TestModeStatus | Should -BeNullOrEmpty
        }

        It 'rejects <case> before dispatch' -ForEach @(
            @{ Case = 'name'; Options = @{ Identity = 'Pilot' } }
            @{ Case = 'missing identity'; Options = @{} }
            @{ Case = 'empty GUID'; Options = @{ Identity = [guid]::Empty } }
            @{ Case = 'raw'; Options = @{ Identity = [guid]::NewGuid(); Raw = $true } }
            @{ Case = 'inventory status'; Options = @{ Identity = [guid]::NewGuid(); Status = $true } }
            @{ Case = 'invalid tenant'; Options = @{ Identity = [guid]::NewGuid(); TenantId = 'a/b' } }
        ) {
            { Get-PurviewAutoSensitivityLabelPolicy -AdminDetail @Options } | Should -Throw '*auto-label*'
            Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 0 -Exactly
        }

        It 'fails without partial output on <_>' -ForEach @(
            'partial HTTP', 'duplicate', 'warning', 'odata warning', 'two rows', 'continued',
            'wrong policy', 'conflicting id', 'negative count', 'missing status', 'missing distribution',
            'nested error', 'envelope error', 'session change'
        ) {
            $kind = $_
            switch ($kind) {
                'partial HTTP' { $http.Status = 206 }
                'duplicate' { $http.Duplicate = $true }
                'warning' { $wire['@adminapi.warnings'] = @('private-auto-blob') }
                'odata warning' { $wire['@odata.warnings'] = 'private-auto-blob' }
                'two rows' { $wire.value += $record }
                'continued' { $wire.LastPage = $false }
                'wrong policy' { $record.Guid = $record.ExchangeObjectId = [guid]::NewGuid().ToString() }
                'conflicting id' { $record.ExchangeObjectId = [guid]::NewGuid().ToString() }
                'negative count' { $record.ItemsMatchedDuringTestMode = -1 }
                'nested error' { $record.Other = @{ ErrorMessage = 'private-auto-blob' } }
                'envelope error' { $wire.DistributionResults = @(@{ ErrorMessage = 'private-auto-blob' }) }
                'missing distribution' { $record.Remove('DistributionStatus') }
                'missing status' { $record.Remove('TestModeStatus') }
                'session change' {
                    Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
                        & (Get-Module PurviewInternals) {
                            $script:purviewPortalSession.Dispose()
                            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                        }
                        $wire
                    }
                }
            }
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewAutoSensitivityLabelPolicy -AdminDetail -Identity $id -TenantId fixture | ForEach-Object { $seen.Add($_) } } |
                Should -Throw 'Unable to verify auto-label policy test status*'
            $seen.Count | Should -Be 0
            ($global:Error | Out-String) | Should -Not -Match 'private-auto'
            if ($kind -eq 'session change') {
                InModuleScope PurviewInternals {
                    $script:purviewPortalSession.Cookies.Count | Should -Be 0
                }
                Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 1 -Exactly
            }
            else {
                Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 1 -Exactly
            }
        }
    }

    It 'rejects HTTP 206 before emitting report rows while preserving default reads' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{
                StatusCode = 206
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":[{"Name":"Pilot","Guid":"11111111-1111-1111-1111-111111111111"}]}'
            }
        }
        { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw '*Unable to retrieve*'
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics } | Should -Throw '*Unable to retrieve*'
        (Get-PurviewAutoSensitivityLabelPolicy).Name | Should -Be Pilot
        (Get-PurviewDlpCompliancePolicy).Name | Should -Be Pilot
        $seen = [Collections.Generic.List[object]]::new()
        { Get-PurviewDlpCompliancePolicy -Status | ForEach-Object { $seen.Add($_) } } | Should -Throw '*Unable to retrieve*'
        $seen.Count | Should -Be 0
    }

    It 'accepts empty body code 204 on HTTP 200 across inventories' {
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultCode":204,"ResultStatus":"Success","ResultData":null}'
            }
        }
        @(Get-PurviewAutoSensitivityLabelPolicy -Status).Count | Should -Be 0
        @(Get-PurviewDlpCompliancePolicy -WithDiagnostics).Count | Should -Be 0
        @(Get-PurviewRetentionPolicy -Location alex@example.com -Workload Exchange).Count | Should -Be 0
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times 3
    }

    It 'checks retention HTTP inventory <ListCode> and detail <DetailCode>' -ForEach @(
        @{ ListCode = 206; DetailCode = 200; Calls = 1 }
        @{ ListCode = 200; DetailCode = 206; Calls = 2 }
        @{ ListCode = 200; DetailCode = 200; Calls = 2 }
    ) {
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            if ($Uri -match 'InvokeCommand') {
                return @{
                    StatusCode = $DetailCode
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"value":[{"Name":"Pilot","ExchangeLocation":["All"],"ExchangeLocationException":[]}]}'
                }
            }
            @{
                StatusCode = $ListCode
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":[{"Name":"Pilot"}]}'
            }
        }
        $lookup = @{ Location = 'alex@example.com'; Workload = 'Exchange'; TenantId = 'fixture-tenant' }
        if ($ListCode -eq 200 -and $DetailCode -eq 200) {
            (Get-PurviewRetentionPolicy @lookup).Name | Should -Be Pilot
        }
        else {
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewRetentionPolicy @lookup | ForEach-Object { $seen.Add($_) } } | Should -Throw
            $seen.Count | Should -Be 0
        }
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Exactly -Times $Calls
    }

    It 'preserves a bare singleton settings array and rejects it as network share evidence' {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{
                StatusCode = 200
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"}]'
            }
        }
        { Get-PurviewEndpointDlpNetworkShareGroup } |
            Should -Throw 'Purview PolicyConfig did not return a verifiable network share group inventory.'
        InModuleScope PurviewInternals {
            $state = Get-PurviewPolicyConfigState
            ($state.Response -is [array]) | Should -BeTrue
            $state.Response.Count | Should -Be 1
        }
        $settings = Get-PurviewDlpSetting
        ($null -eq $settings.NetworkShareGroups) | Should -BeTrue
        ($null -eq $settings.NetworkShareGroupCount) | Should -BeTrue
    }

    It 'requires HTTP 200 before reporting an empty network share inventory' {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-WebRequest -ModuleName PurviewInternals {
            @{
                StatusCode = $httpCode
                Headers = @{ 'Content-Type' = 'application/json' }
                Content = '{"ResultData":[{"DlpNetworkShareGroupsPsws":[],"DlpNetworkShareGroups":"{\"groups\":[]}"}]}'
            }
        }
        $httpCode = 206
        { Get-PurviewEndpointDlpNetworkShareGroup } | Should -Throw
        { Get-PurviewDlpSetting } | Should -Throw
        (Get-PurviewDlpSetting -Raw).ResultData.Count | Should -Be 1
        $httpCode = 200
        @(Get-PurviewEndpointDlpNetworkShareGroup).Count | Should -Be 0
        (Get-PurviewDlpSetting).NetworkShareGroupCount | Should -Be 0
    }

    It 'preserves offset text through the proxy only for the new reports' {
        $label = Get-PurviewAutoSensitivityLabelPolicy -Status
        $policy = Get-PurviewDlpCompliancePolicy -WithDiagnostics
        foreach ($actual in $label.LastSimulationCompletionDate, $policy.LastStatusUpdateTime) {
            $actual | Should -BeOfType [string]
            $actual | Should -BeExactly $dateText
        }
        (Get-PurviewAutoSensitivityLabelPolicy).LastSimulationCompletionDate | Should -BeOfType [datetime]
        (Get-PurviewDlpCompliancePolicy -Raw).ResultData[0].LastStatusUpdateTime | Should -BeOfType [datetime]
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 4 -Exactly
    }

    It 'rejects invalid offsets before the decoder can normalize them' {
        $dateText = '2024-02-29T13:45:06+15:00'
        { Get-PurviewAutoSensitivityLabelPolicy -Status } | Should -Throw "Invalid policy report field 'LastSimulationCompletionDate'."
        { Get-PurviewDlpCompliancePolicy -WithDiagnostics } | Should -Throw "Invalid policy report field 'LastStatusUpdateTime'."
        Should -Invoke Invoke-WebRequest -ModuleName PurviewInternals -Times 2 -Exactly
    }
}
