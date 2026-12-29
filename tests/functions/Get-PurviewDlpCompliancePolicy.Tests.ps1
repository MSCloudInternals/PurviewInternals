Describe 'Get-PurviewDlpCompliancePolicy status' {
    BeforeEach {
        $policy = @{
            Name = 'Pilot'; Guid = '11111111-1111-1111-1111-111111111111'
            Mode = 'TestWithNotifications'; DistributionStatus = 'Pending'; DistributionSyncStatus = 'Success'
            SimulationStatus = $null; ExpectedLocations = 0L; CompletedLocations = 0L; FailedLocations = 0L
            ErrorMetadata = @{ Detail = 'private' }; DistributionResults = @('private'); ExchangeLocation = @('private')
        }
        $response = @{ ResultData = @($policy) }
        Mock Invoke-PurviewRegisteredRoute { $response } -ModuleName PurviewInternals
    }

    It 'keeps default records, raw envelopes and summary routing unchanged' {
        $policy.Remove('Guid')
        [object]::ReferenceEquals((Get-PurviewDlpCompliancePolicy -Identity pilot), $policy) | Should -BeTrue
        [object]::ReferenceEquals((Get-PurviewDlpCompliancePolicy -Raw), $response) | Should -BeTrue
        [object]::ReferenceEquals((Get-PurviewDlpCompliancePolicy -Summary), $policy) | Should -BeTrue
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetDlpCompliancePolicySummary'
        }
    }

    It 'binds -S to the summary route' {
        (Get-PurviewDlpCompliancePolicy -S).Name | Should -Be 'Pilot'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetDlpCompliancePolicySummary'
        }
    }

    It 'rejects conflicting switches before dispatch' {
        { Get-PurviewDlpCompliancePolicy -Status -Raw } | Should -Throw '*-Status*'
        { Get-PurviewDlpCompliancePolicy -Status -Summary } | Should -Throw '*-Status*'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 0
    }

    It 'reports only independent service fields from a single detail read' {
        $row = Get-PurviewDlpCompliancePolicy -Status -TenantId 'example' -Name pilot
        $row.PSObject.TypeNames[0] | Should -Be 'PurviewPortal.DlpCompliancePolicyStatus'
        $row.PSObject.Properties.Name | Should -Be @('Name','Guid','Mode','DistributionStatus','DistributionSyncStatus','SimulationStatus','ExpectedLocations','CompletedLocations','FailedLocations')
        $row.Name | Should -BeExactly 'Pilot'
        $row.Guid | Should -Be $policy.Guid
        $row.Mode | Should -Be 'TestWithNotifications'
        $row.DistributionStatus | Should -Be 'Pending'
        $row.DistributionSyncStatus | Should -Be 'Success'
        $null -eq $row.SimulationStatus | Should -BeTrue
        foreach ($field in 'ExpectedLocations','CompletedLocations','FailedLocations') {
            $row.$field | Should -BeOfType [long]
            $row.$field | Should -Be 0
        }
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'GetDlpCompliancePolicy' -and $TenantId -eq 'example' -and $PreserveJsonArray
        }
    }

    It 'does not infer success from enabled mode, missing counts or zero failures' {
        $policy.Mode = 'Enable'
        $policy.DistributionSyncStatus = 'Pending'
        $policy.ExpectedLocations = $null
        $policy.Remove('CompletedLocations')
        Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ value = @([pscustomobject]$policy) } } -ModuleName PurviewInternals
        $row = Get-PurviewDlpCompliancePolicy -Status -Guid $policy.Guid
        $row.DistributionSyncStatus | Should -Be 'Pending'
        $row.PSObject.Properties.Name | Should -Contain CompletedLocations
        $null -eq $row.ExpectedLocations | Should -BeTrue
        $null -eq $row.CompletedLocations | Should -BeTrue
        $row.FailedLocations | Should -Be 0
    }

    It 'rejects a numeric name even when the requested identity is its string representation' {
        $policy.Name = 123
        { Get-PurviewDlpCompliancePolicy -Status -Identity '123' } | Should -Throw '*valid policy GUID and name*'
    }

    It 'matches the exact <Field> before projecting the policy' -ForEach @(
        @{ Field = 'Guid' }
        @{ Field = 'PolicyId' }
        @{ Field = 'ImmutableId' }
        @{ Field = 'Id' }
        @{ Field = 'Identity' }
    ) {
        $policy[$Field] = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $target = $policy[$Field].ToUpperInvariant()
        (Get-PurviewDlpCompliancePolicy -Status -Identity $target).Name | Should -Be 'Pilot'
        @(Get-PurviewDlpCompliancePolicy -Status -Identity $target.Substring(1)) | Should -HaveCount 0
    }

    It 'preserves an Int32 zero and rejects a double zero for location counts' {
        $policy.ExpectedLocations = [int]0
        $row = Get-PurviewDlpCompliancePolicy -Status
        $row.ExpectedLocations | Should -BeOfType [int]
        $row.ExpectedLocations | Should -Be 0
        $policy.ExpectedLocations = [double]0.0
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw '*Invalid DLP policy location count*'
    }

    It 'matches only literal scalar identifiers before projection' {
        $policy.PolicyId = @('hidden')
        $policy.DisplayName = 'Other'
        $policy.Id = $true
        (Get-PurviewDlpCompliancePolicy -Status -Identity OTHER).Name | Should -Be 'Pilot'
        foreach ($target in 'hidden','True','Pil*','Pilo') {
            @(Get-PurviewDlpCompliancePolicy -Status -Identity $target) | Should -HaveCount 0
        }
    }

    It 'rejects <Field> safely before returning a match' -ForEach @(
        @{ Field = 'Guid'; Bad = $null }
        @{ Field = 'Guid'; Bad = [guid]::Empty }
        @{ Field = 'Guid'; Bad = 'private' }
        @{ Field = 'Name'; Bad = ' ' }
        @{ Field = 'Name'; Bad = @('private') }
        @{ Field = 'Mode'; Bad = @{ text = 'private' } }
        @{ Field = 'DistributionStatus'; Bad = $true }
        @{ Field = 'DistributionSyncStatus'; Bad = @('Success') }
        @{ Field = 'SimulationStatus'; Bad = 1 }
        @{ Field = 'ExpectedLocations'; Bad = '0' }
        @{ Field = 'CompletedLocations'; Bad = -1 }
        @{ Field = 'FailedLocations'; Bad = 0.5 }
        @{ Field = 'FailedLocations'; Bad = @(0) }
        @{ Field = 'ResultCode'; Bad = 403 }
        @{ Field = 'error'; Bad = @{ message = 'private' } }
    ) {
        $other = $policy.Clone()
        $other.Name = 'Other'
        $other.Guid = '22222222-2222-2222-2222-222222222222'
        $other[$Field] = $Bad
        $response.ResultData += $other
        $seen = [Collections.Generic.List[object]]::new()
        $failure = { Get-PurviewDlpCompliancePolicy -Status -Identity Pilot | ForEach-Object { $seen.Add($_) } } |
            Should -Throw -PassThru
        $failure.Exception.Message | Should -Not -Match 'private'
        $seen.Count | Should -Be 0
    }

    It 'keeps service and transport error details out of the status response' {
        $response.ResultCode = 'Failed'
        $response.ErrorMessage = 'private'
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw "Purview DataInsights reported an error for 'GetDlpCompliancePolicy'."
        Mock Invoke-PurviewRegisteredRoute { throw 'private' } -ModuleName PurviewInternals
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw 'Unable to retrieve DLP policy status.'
        { Get-PurviewDlpCompliancePolicy } | Should -Throw 'private'
    }

    It 'preserves an unknown sync state and positive counts without deriving a result' {
        $policy.Remove('DistributionSyncStatus')
        $policy.ExpectedLocations = 3L
        $policy.CompletedLocations = 3L
        $row = Get-PurviewDlpCompliancePolicy -Status
        $row.ExpectedLocations | Should -Be 3
        $row.CompletedLocations | Should -Be 3
        $row.PSObject.Properties.Name | Should -Contain DistributionSyncStatus
        $null -eq $row.DistributionSyncStatus | Should -BeTrue
    }

    It 'uses the shared error check even for an empty response with a zero count' {
        $response.ResultCode = 500
        $response.RecordCount = 0
        $response.ResultData = @()
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw "Purview DataInsights reported an error for 'GetDlpCompliancePolicy'."
    }

    It 'checks the full nine-row collection before filtering and permits unknown totals' {
        $response.LastPage = $true
        $response.RecordCount = 9L
        $response.TotalResultCount = -1L
        $response.ResultData = foreach ($number in 1..9) {
            [pscustomobject]@{ Name = "Pilot $number"; Guid = [guid]::NewGuid().ToString() }
        }
        (Get-PurviewDlpCompliancePolicy -Status -Identity 'Pilot 3').Name | Should -Be 'Pilot 3'
    }

    It 'accepts an unknown record count and matching total in a value envelope' {
        Mock Invoke-PurviewRegisteredRoute {
            [pscustomobject]@{ value = @($policy); RecordCount = -1; TotalResultCount = 1 }
        } -ModuleName PurviewInternals
        (Get-PurviewDlpCompliancePolicy -Status).Name | Should -Be 'Pilot'
    }

    It 'rejects mismatched or malformed <Field> on populated status responses only' -ForEach @(
        @{ Field = 'RecordCount' }
        @{ Field = 'TotalResultCount' }
    ) {
        foreach ($bad in 0, 2L, -2, '1', [double]1.0, $true, @(1), $null) {
            $response[$Field] = $bad
            { Get-PurviewDlpCompliancePolicy -Status -Identity Pilot } | Should -Throw '*Invalid or incomplete*'
            (Get-PurviewDlpCompliancePolicy).Name | Should -Be 'Pilot'
        }
    }

    It 'accepts explicit terminal status paging fields' {
        $response.HasMorePages = $false
        $response.'@odata.nextLink' = ''
        (Get-PurviewDlpCompliancePolicy -Status).Name | Should -Be 'Pilot'
    }

    It 'rejects <Problem> before emitting status rows, including on empty responses' -ForEach @(
        @{ Problem = 'more pages'; Field = 'HasMorePages'; Bad = $true }
        @{ Problem = 'string flag'; Field = 'HasMorePages'; Bad = 'false' }
        @{ Problem = 'numeric flag'; Field = 'HasMorePages'; Bad = 0 }
        @{ Problem = 'null flag'; Field = 'HasMorePages'; Bad = $null }
        @{ Problem = 'next link'; Field = '@odata.nextLink'; Bad = 'next-page' }
        @{ Problem = 'non-string link'; Field = '@odata.nextLink'; Bad = $false }
        @{ Problem = 'array link'; Field = '@odata.nextLink'; Bad = @() }
    ) {
        $response[$Field] = $Bad
        $response.LastPage = $true
        (Get-PurviewDlpCompliancePolicy).Name | Should -Be 'Pilot'
        foreach ($payload in $response, @{ value = @(); $Field = $Bad }, [pscustomobject]@{ ResultCode = 204; ResultData = $null; $Field = $Bad }) {
            Mock Invoke-PurviewRegisteredRoute { $payload } -ModuleName PurviewInternals
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpCompliancePolicy -Status | ForEach-Object { $seen.Add($_) } } |
                Should -Throw '*Invalid or incomplete*'
            $seen.Count | Should -Be 0
        }
    }

    It 'accepts a genuine empty <Shape>' -ForEach @(
        @{ Shape = 'array'; Payload = @() }
        @{ Shape = 'ResultData array'; Payload = @{ ResultData = @() } }
        @{ Shape = 'value array'; Payload = @{ value = @() } }
        @{ Shape = '204 response'; Payload = [pscustomobject]@{
            ResultCode = 204L; ResultData = $null; LastPage = $true; RecordCount = 0; TotalResultCount = -1L
            ErrorData = @{ ErrorMessage = '' }; HasMorePages = $false; '@odata.nextLink' = $null
        } }
    ) {
        Mock Invoke-PurviewRegisteredRoute { return ,$Payload } -ModuleName PurviewInternals
        @(Get-PurviewDlpCompliancePolicy -Status) | Should -HaveCount 0
    }

    It 'rejects <Shape> for status' -ForEach @(
        @{ Shape = 'null transport'; Payload = $null }
        @{ Shape = 'missing collection'; Payload = @{ ResultCode = 204 } }
        @{ Shape = 'null ResultData'; Payload = @{ ResultCode = 200; ResultData = $null } }
        @{ Shape = 'null value'; Payload = @{ ResultCode = 204; value = $null } }
        @{ Shape = 'non-scalar code'; Payload = @{ ResultCode = @(204); ResultData = $null } }
        @{ Shape = '204 with errors'; Payload = @{ ResultCode = 204; ResultData = $null; ErrorData = @{ ErrorMessage = 'private' } } }
        @{ Shape = '204 with more pages'; Payload = @{ ResultCode = 204; ResultData = $null; LastPage = $false } }
        @{ Shape = '204 with records'; Payload = @{ ResultCode = 204; ResultData = $null; RecordCount = 1 } }
        @{ Shape = 'empty array with positive total'; Payload = @{ ResultData = @(); TotalResultCount = 1 } }
        @{ Shape = 'null row'; Payload = @($null) }
    ) {
        Mock Invoke-PurviewRegisteredRoute { return ,$Payload } -ModuleName PurviewInternals
        $failure = { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw -PassThru
        $failure.Exception.Message | Should -Not -Match 'private'
    }

    It 'rejects partial or singleton data only in the status view' {
        foreach ($payload in $policy, @{ ResultData = $policy }, @{ value = $policy },
            @($policy, $null), @{ ResultData = @($policy, $null) }, @{ value = @($null, $policy) },
            @{ ResultCode = 204; ResultData = @($policy) }) {
            Mock Invoke-PurviewRegisteredRoute { return ,$payload } -ModuleName PurviewInternals
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewDlpCompliancePolicy -Status -Identity Pilot | ForEach-Object { $seen.Add($_) } } |
                Should -Throw '*Invalid or incomplete*'
            $seen.Count | Should -Be 0
            (Get-PurviewDlpCompliancePolicy).Name | Should -Be 'Pilot'
        }
    }

    It 'keeps default null transport and null ResultData behavior' {
        Mock Invoke-PurviewRegisteredRoute { $null } -ModuleName PurviewInternals
        @(Get-PurviewDlpCompliancePolicy) | Should -HaveCount 0
        Mock Invoke-PurviewRegisteredRoute { @{ ResultData = $null } } -ModuleName PurviewInternals
        @(Get-PurviewDlpCompliancePolicy) | Should -HaveCount 0
    }

    It 'rejects ambiguous envelopes and nested collections' {
        $response.value = @($policy)
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw '*Ambiguous*'
        $response = @{ ResultData = @(,@($policy)) }
        { Get-PurviewDlpCompliancePolicy -Status } | Should -Throw '*Invalid record*'
    }
}
