Describe 'Retention location lookup' {
    BeforeEach {
        $lookup = @{ Workload = 'Exchange'; Location = 'alex@example.com'; TenantId = 'tenant' }
        $inventory = @{ ResultData = @(@{ Name = 'Pilot'; ExchangeLocation = @() }) }
        $policy = [pscustomobject]@{
            Name = 'Pilot'
            ExchangeLocation = @([pscustomobject]@{ Name = 'All' })
            ExchangeLocationException = @()
            SharePointLocation = @()
            SharePointLocationException = @()
            OneDriveLocation = @()
            OneDriveLocationException = @()
            AdaptiveScopeLocation = @()
        }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $inventory }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @($policy) } }
    }

    It 'reports the detail status independently of an exclusion without extra requests' {
        $inventory.ResultData[0].Enabled = $true
        $policy.ExchangeLocationException = @($lookup.Location)
        $policy | Add-Member -NotePropertyMembers @{
            Enabled = $false
            DistributionStatus = 'Success'
            DistributionSyncStatus = 'Unknown'
        }
        $row = Get-PurviewRetentionPolicy @lookup -IncludePolicyStatus
        $row.PSObject.Properties.Name | Should -Be @('Name','PolicyIdentity','Workload','Location','Assessment',
            'Enabled','DistributionStatus','DistributionSyncStatus')
        $row.Assessment | Should -Be Excluded
        $row.Enabled | Should -BeFalse
        $row.DistributionStatus | Should -BeExactly 'Success'
        $row.DistributionSyncStatus | Should -BeExactly 'Unknown'
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'keeps each status with its own validated policy and preserves future state names' {
        $inventory.ResultData += @{ Name = 'Second'; PolicyId = 'two' }
        $policy | Add-Member -NotePropertyMembers @{ Enabled = $true; DistributionStatus = 'Success' }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            @{ value = @(@{ Name = 'Second'; PolicyId = 'two'; Enabled = $false; DistributionStatus = 'NewState' }) }
        } -ParameterFilter { $Parameters.Identity -eq 'two' }
        $rows = @(Get-PurviewRetentionPolicy @lookup -IncludePolicyStatus)
        $rows.Name | Should -Be @('Pilot', 'Second')
        $rows.Enabled | Should -Be @($true, $false)
        $rows.DistributionStatus | Should -Be @('Success', 'NewState')
        $rows[1].Assessment | Should -Be Unknown
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2
    }

    It 'leaves unavailable status fields null even with an All binding' {
        $policy | Add-Member -NotePropertyName Enabled -NotePropertyValue $null
        $row = Get-PurviewRetentionPolicy @lookup -IncludePolicyStatus
        $row.Assessment | Should -Be IncludedByAll
        foreach ($field in 'Enabled','DistributionStatus','DistributionSyncStatus') {
            $row.PSObject.Properties.Name | Should -Contain $field
            $row.$field | Should -BeNullOrEmpty
        }
    }

    It 'withholds earlier assessments when a later <Field> is malformed' -ForEach @(
        @{ Field = 'Enabled'; Value = 'false' }
        @{ Field = 'DistributionStatus'; Value = @('Success') }
        @{ Field = 'DistributionSyncStatus'; Value = "Pending`nPRIVATE" }
        @{ Field = 'DistributionSyncStatus'; Value = ' ' }
    ) {
        $inventory.ResultData += @{ Name = 'Second'; PolicyId = 'two' }
        $second = @{ Name = 'Second'; PolicyId = 'two' }
        $second[$Field] = $Value
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @($second) } } -ParameterFilter { $Parameters.Identity -eq 'two' }
        $seen = [Collections.Generic.List[object]]::new()
        { Get-PurviewRetentionPolicy @lookup -IncludePolicyStatus | ForEach-Object { $seen.Add($_) } } |
            Should -Throw "Invalid retention policy status field '$Field'."
        $seen.Count | Should -Be 0
    }

    It 'keeps service-specific retention codes outside the aggregate report allowlist' {
        $inventory.ResultStatus = 'Success'
        $inventory.ResultData[0].ResultStatus = 'Success'
        $inventory.ResultCode = 'Success'
        $inventory.ResultData[0].ResultCode = 'Success'
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be IncludedByAll
    }

    It 'uses the setter readback context and projects only location evidence' {
        $row = Get-PurviewRetentionPolicy @lookup
        $row.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.RetentionPolicyLocationAssessment'
        $row.Assessment | Should -Be IncludedByAll
        $row.PolicyIdentity | Should -Be Pilot
        $row.Location | Should -Be $lookup.Location
        $row.PSObject.Properties.Name | Should -Be @('Name','PolicyIdentity','Workload','Location','Assessment')
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Name -eq 'GetRetentionPolicy' -and $TenantId -eq 'tenant' -and $PreserveJsonArray
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Get-RetentionCompliancePolicy' -and $Parameters.Identity -eq 'Pilot' -and
            $Parameters.DistributionDetail -eq $true -and $Parameters.Count -eq 2 -and
            $AdditionalHeaders['x-servicetype'] -ceq 'Ucc' -and $AdditionalHeaders['x-clientpkgversion'] -eq '1.1.722.14' -and
            $ClientPage -ceq 'datalifecyclemanagementretentionpolicies@mip' -and
            $RefererPath -ceq '/datalifecyclemanagement/microsoft365/retentionpolicies' -and
            $TenantId -eq 'tenant' -and $PreserveJsonArray
        }
    }

    It 'keeps unresolved inclusions unknown alongside All (All first = <AllFirst>)' -ForEach @(
        @{ AllFirst = $true }
        @{ AllFirst = $false }
    ) {
        $policy.ExchangeLocation += [pscustomobject]@{ Name = 'Unresolved' }
        if (-not $AllFirst) { [array]::Reverse($policy.ExchangeLocation) }
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be Unknown

        $policy.ExchangeLocation += $lookup.Location
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be IncludedExplicitly
        $policy.ExchangeLocationException = @($lookup.Location)
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be Excluded
    }

    It 'checks the selected workload and gives exceptions precedence' {
        $site = 'https://example.sharepoint.com/sites/Pilot'
        $policy.SharePointLocation = @(@{ ImmutableIdentity = $site.ToUpperInvariant() })
        (Get-PurviewRetentionPolicy -Location $site -Workload SharePoint).Assessment | Should -Be IncludedExplicitly
        (Get-PurviewRetentionPolicy -Location $site -Workload OneDrive).Assessment | Should -Be NotIncluded
        $policy.SharePointLocationException = @($site)
        (Get-PurviewRetentionPolicy -Location $site -Workload SharePoint).Assessment | Should -Be Excluded
        $policy.ExchangeLocationException = @(@{ Name = 'ALEX@example.com' })
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be Excluded
    }

    It 'reports <Expected> for <Field> with incomplete or adaptive evidence' -ForEach @(
        @{ Field = 'ExchangeLocation'; Data = $null; Expected = 'Unknown' }
        @{ Field = 'ExchangeLocation'; Data = 'All'; Expected = 'Unknown' }
        @{ Field = 'ExchangeLocationException'; Data = @(@{ Name = 'Unresolved' }); Expected = 'Unknown' }
        @{ Field = 'ExchangeLocationException'; Data = @($null); Expected = 'Unknown' }
        @{ Field = 'AdaptiveScopeLocation'; Data = @('Finance'); Expected = 'Unsupported' }
    ) {
        $policy.$Field = $Data
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be $Expected
    }

    It 'does not treat missing <_> as empty' -ForEach @('AdaptiveScopeLocation','ExchangeLocation','ExchangeLocationException') {
        $policy.PSObject.Properties.Remove($_)
        (Get-PurviewRetentionPolicy @lookup).Assessment | Should -Be Unknown
    }

    It 'compares equivalent <_> site URLs for both bindings and exceptions' -ForEach @('SharePoint', 'OneDrive') {
        $workload = $_
        $original = 'https://Example.com:443/sites/Team/'
        $canonical = 'https://example.com/sites/team'
        $policy."${workload}Location" = @(@{ ImmutableIdentity = $canonical })
        $row = Get-PurviewRetentionPolicy -Location $original -Workload $workload
        $row.Location | Should -BeExactly $original
        $row.Assessment | Should -Be IncludedExplicitly
        (Get-PurviewRetentionPolicy -Location 'https://example.com:8443/sites/team' -Workload $workload).Assessment | Should -Be NotIncluded
        $policy."${workload}Location" = @('All')
        $policy."${workload}LocationException" = @(@{ Name = $original })
        $row = Get-PurviewRetentionPolicy -Location $canonical -Workload $workload
        $row.Location | Should -BeExactly $canonical
        $row.Assessment | Should -Be Excluded
    }

    It 'rejects name-only detail when inventory assigns <_>' -ForEach @(
        'PolicyId', 'PolicyGuid', 'Guid', 'Identity', 'ImmutableId', 'ImmutableIdentity', 'ExchangeObjectId', 'Id'
    ) {
        $inventory.ResultData[0][$_] = '11111111-2222-3333-4444-555555555555'
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*does not match the inventory*'
    }

    It 'rejects <Field> on otherwise valid inventory and detail responses' -ForEach @(
        @{ Field = 'ResultStatus'; Data = 'PartialSuccess' }
        @{ Field = 'ResultStatus'; Data = 'PartialContent' }
        @{ Field = 'ResultCode'; Data = 'PartialSuccess' }
        @{ Field = 'ResultCode'; Data = '+206' }
        @{ Field = 'ResultCode'; Data = '0206' }
        @{ Field = 'ResultCode'; Data = '206.0' }
        @{ Field = 'ResultCode'; Data = 206 }
        @{ Field = 'ResultCode'; Data = '206' }
        @{ Field = 'LastPage'; Data = $null }
    ) {
        $inventory[$Field] = $Data
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*incomplete retention*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0

        $inventory.Remove($Field)
        $response = [pscustomobject]@{ value = @($policy) }
        $response | Add-Member -NotePropertyName $Field -NotePropertyValue $Data
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { $response }
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*incomplete retention*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'matches inventory <InventoryField> to detail <DetailField> without weakening ID checks' -ForEach @(
        @{ InventoryField = 'DisplayName'; DetailField = 'Name' }
        @{ InventoryField = 'Name'; DetailField = 'DisplayName' }
    ) {
        $inventory.ResultData = @(@{ $InventoryField = 'Pilot' })
        $policy.PSObject.Properties.Remove('Name')
        $policy | Add-Member -NotePropertyName $DetailField -NotePropertyValue 'PILOT'
        $row = Get-PurviewRetentionPolicy @lookup
        $row.Name | Should -BeExactly 'Pilot'
        $row.PolicyIdentity | Should -BeExactly 'Pilot'
        $row.Assessment | Should -Be IncludedByAll

        $inventory.ResultData[0].PolicyId = 'first'
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*does not match the inventory*'
        $policy | Add-Member -NotePropertyName PolicyGuid -NotePropertyValue 'wrong'
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*does not match the inventory*'
        $policy.PolicyGuid = 'first'
        $policy.$DetailField = 'Other'
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*does not match the inventory*'
    }

    It 'does not let matching DisplayName hide a conflicting Name' {
        $inventory.ResultData[0].DisplayName = 'Pilot'
        $policy | Add-Member -NotePropertyName DisplayName -NotePropertyValue 'Pilot'
        $policy.Name = 'Other'
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*does not match the inventory*'
    }

    It 'rejects LastPage false before reading details' {
        $inventory.LastPage = $false
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*incomplete retention*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'matches assigned policy IDs and falls back to case-insensitive names for name-only inventory' {
        $policy | Add-Member -NotePropertyName PolicyGuid -NotePropertyValue 'first'
        $inventory.ResultData[0].PolicyId = 'first'
        $inventory.ResultData += @{ Name = 'Second' }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            @{ value = @(@{
                Name = 'SECOND'
                ExchangeLocation = @('other@example.com')
                ExchangeLocationException = @()
                AdaptiveScopeLocation = @()
            }) }
        } -ParameterFilter { $Parameters.Identity -eq 'Second' }
        $rows = @(Get-PurviewRetentionPolicy @lookup)
        $rows.Name | Should -Be @('Pilot','Second')
        $rows.Assessment | Should -Be @('IncludedByAll','NotIncluded')
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 2
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.Identity -eq 'first'
        }
    }

    It 'requires a concrete location and supported workload before inventory reads' {
        { Get-PurviewRetentionPolicy -Location ' ' -Workload Exchange } | Should -Throw
        { Get-PurviewRetentionPolicy -Location 'All' -Workload Exchange } | Should -Throw
        { Get-PurviewRetentionPolicy -Location 'alex@example.com' -Workload Teams } | Should -Throw
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects invalid <Workload> literals before any read' -ForEach @(
        @{ Workload = 'Exchange'; Invalid = @('Pilot', 'https://example.com', 'https://alex@example.com',
            'alex@', 'alex@domain', 'alex@@example.com', 'a..b@example.com', '*@example.com',
            'Alex <alex@example.com>', 'alex@-example.com', ' alex@example.com') }
        @{ Workload = 'SharePoint'; Invalid = @('alex@example.com', 'http://example.com', 'https://',
            'https://example.com/sites/*', 'https://example.com/a b', 'https://example.com/%zz') }
        @{ Workload = 'OneDrive'; Invalid = @('alex@example.com', '/personal/alex', 'https://user@example.com',
            'https://example.com/?a=1', 'https://example.com/#fragment', 'https://bad_host.example.com') }
    ) {
        foreach ($literal in ($Invalid + @([guid]::Empty.ToString(), 'not-a-guid'))) {
            { Get-PurviewRetentionPolicy -Location $literal -Workload $Workload } | Should -Throw
        }
        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 0
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'accepts nonzero GUIDs for <_>' -ForEach @('Exchange', 'SharePoint', 'OneDrive') {
        $id = '11111111-2222-3333-4444-555555555555'
        $policy."${_}Location" = @(@{ ImmutableIdentity = "{$id}" })
        (Get-PurviewRetentionPolicy -Location $id -Workload $_).Assessment | Should -Be IncludedExplicitly
    }

    It 'accepts typed completion indicators and literal mailbox and site paths' {
        $inventory.HasMorePages = $false
        $inventory.LastPage = $true
        $inventory.'@odata.nextLink' = $null
        $inventory.TotalResultCount = 1
        (Get-PurviewRetentionPolicy -Location 'alex.s+test@example.com' -Workload Exchange).Assessment | Should -Be IncludedByAll
        (Get-PurviewRetentionPolicy -Location 'https://example.com/sites/A%20B' -Workload SharePoint).Assessment | Should -Be NotIncluded
    }

    It 'rejects malformed continuation metadata before detail reads' {
        foreach ($inventory in @(
            @{ ResultData = @($policy); HasMorePages = 0 }
            @{ ResultData = @($policy); HasMorePages = $null }
            [pscustomobject]@{ ResultData = @($policy); '@odata.nextLink' = $false }
            @{ ResultData = @($policy); NextLink = 0 }
            @{ ResultData = @($policy); HasMore = '' }
            @{ ResultData = @($policy); ContinuationToken = $false }
        )) {
            { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*incomplete retention*'
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'returns no assessments or detail requests for an empty validated inventory' {
        $inventory.ResultData = @()
        @(Get-PurviewRetentionPolicy @lookup) | Should -HaveCount 0
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'preserves list and raw modes and rejects raw lookup' {
        (Get-PurviewRetentionPolicy).Name | Should -Be Pilot
        (Get-PurviewRetentionPolicy -Raw).ResultData.Name | Should -Be Pilot
        { Get-PurviewRetentionPolicy @lookup -Raw } | Should -Throw
        { Get-PurviewRetentionPolicy -Raw -IncludePolicyStatus } | Should -Throw
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'rejects incomplete, duplicate, failed or oversized inventories before fan-out' {
        foreach ($inventory in @(
            @{ value = @(@{ Name = 'One' }); HasMorePages = $true }
            @{ value = @(@{ Name = 'One' }); TotalResultCount = 2 }
            @{ value = @(@{ Name = 'One' }, @{ Name = 'ONE' }) }
            @{ value = @(@{ Name = 'One' }, $null) }
            @{ value = @(@{ Name = 'One'; HasMore = $true }) }
            @{ value = @(@{ Name = 'One'; ResultStatus = 'PartialContent' }) }
            @{ value = @(@{ Name = 'One'; ResultCode = 500 }) }
            @{ value = @(1..101 | ForEach-Object { @{ Name = "Policy $_" } }) }
        )) {
            { Get-PurviewRetentionPolicy @lookup } | Should -Throw
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 0
    }

    It 'withholds the first policy when a later detail fails validation' {
        $inventory.ResultData += @{ Name = 'Second'; PolicyId = 'two' }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { $bad } -ParameterFilter { $Parameters.Identity -eq 'two' }
        $attempt = 0
        foreach ($bad in @(
            @{ value = @(@{ Name = 'Second'; PolicyId = 'two'; HasMore = $true }) }
            @{ value = @(@{ Name = 'Second'; PolicyId = 'two'; ResultStatus = 'PartialSuccess' }) }
            @{ value = @(@{ Name = 'Second'; PolicyId = 'two'; ResultCode = 'partialSUCCESS' }) }
            @{ ResultCode = 206; value = @(@{ Name = 'Second'; PolicyId = 'two' }) }
            @{ LastPage = $null; value = @(@{ Name = 'Second'; PolicyId = 'two' }) }
            @{ value = @(@{ Name = 'Second' }) }
            @{ value = @(@{ Name = 'Other' }) }
            @{ value = @(@{ Name = 'Second'; PolicyGuid = 'wrong' }) }
            @{ value = @(@{ Name = 'Second'; ErrorMessage = 'failed' }) }
            @{ value = @(@{ Name = 'Second' }, @{ Name = 'Third' }) }
            @{ value = @() }
            @{ value = @{ Name = 'Second' } }
        )) {
            $seen = [Collections.Generic.List[object]]::new()
            { Get-PurviewRetentionPolicy @lookup | ForEach-Object { $seen.Add($_) } } | Should -Throw
            $seen.Count | Should -Be 0
            $attempt++
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times $attempt -ParameterFilter {
                $Parameters.Identity -eq 'Pilot'
            }
            Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times $attempt -ParameterFilter {
                $Parameters.Identity -eq 'two'
            }
        }
    }

    It 'fails if the active tenant changes during detail reads' {
        $state = @{ Tenant = 'first' }
        Mock Resolve-PurviewSessionTenantId -ModuleName PurviewInternals { $state.Tenant }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            $state.Tenant = 'second'
            @{ value = @($policy) }
        }
        { Get-PurviewRetentionPolicy @lookup } | Should -Throw '*changed*'
    }
}
