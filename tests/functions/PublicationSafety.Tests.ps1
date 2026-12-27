Describe 'Validated retention pipeline targets' {
    BeforeEach {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { throw 'Unexpected dispatch' }
    }

    It 'rejects an entire <Kind> batch before dispatch' -ForEach @(
        @{ Kind = 'failed'; Batch = @{ ResultStatus = 'Failed'; ResultData = @(@{ Name = 'Pilot' }) } }
        @{ Kind = 'numeric failure'; Batch = @{ ResultCode = 500; ResultData = @(@{ Name = 'Pilot' }) } }
        @{ Kind = 'string failure'; Batch = @{ ResultCode = '500'; ResultData = @(@{ Name = 'Pilot' }) } }
        @{ Kind = 'named failure'; Batch = @{ ResultCode = 'Forbidden'; ResultData = @(@{ Name = 'Pilot' }) } }
        @{ Kind = 'duplicate'; Batch = @{ value = @(@{ Name = 'Pilot' }, @{ Name = 'PILOT' }) } }
        @{ Kind = 'shared ID'; Batch = @{ value = @(
            @{ Identity = 'First'; PolicyId = '11111111-1111-1111-1111-111111111111' }
            @{ Identity = 'Second'; PolicyId = '11111111-1111-1111-1111-111111111111' }
        ) } }
        @{ Kind = 'fallback collision'; Batch = @{ value = @(@{ Name = 'Pilot'; Guid = 'one' }, @{ Name = 'Pilot' }) } }
        @{ Kind = 'invalid display name'; Batch = @{ value = @(@{ Name = @('Pilot','Other'); Guid = 'one' }) } }
        @{ Kind = 'late error'; Batch = @{ value = @(@{ Name = 'Pilot' }, @{ Name = 'Other'; ErrorData = @{ ErrorMessage = 'failed' } }) } }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $Batch }
        { Get-PurviewRetentionPolicy | Remove-PurviewRetentionPolicy -Confirm:$false } | Should -Throw
        { $Batch | Remove-PurviewRetentionPolicy -Confirm:$false } | Should -Throw
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly
    }

    It 'passes a single valid target to the removal command once' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { @{ ResultCode = 200; ResultData = @(@{ Name = 'Pilot' }) } }
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @() } }
        Get-PurviewRetentionPolicy | Remove-PurviewRetentionPolicy -Confirm:$false
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 1 -Exactly -ParameterFilter {
            $CmdletName -eq 'Remove-RetentionCompliancePolicy' -and $Parameters.Identity -eq 'Pilot'
        }
    }

    It 'checks all identifiers before streaming <Getter> and accepts ImmutableIdentity' -ForEach @(
        @{ Getter = 'Get-PurviewRetentionRule' }
        @{ Getter = 'Get-PurviewAutoSensitivityLabelRule' }
    ) {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            @{ value = @(@{ Name = 'Pilot' }, @{ Name = @('Pilot','Other'); RuleId = 'rule-2' }) }
        }
        $seen = [Collections.Generic.List[object]]::new()
        { & $Getter -Identity Pilot | ForEach-Object { $seen.Add($_) } } | Should -Throw '*non-scalar*'
        $seen.Count | Should -Be 0
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals { @{ value = @(@{ Name = 'Pilot'; ImmutableIdentity = 'rule-3' }) } }
        (& $Getter -Identity rule-3).Name | Should -BeExactly 'Pilot'
    }

    It 'rejects invalid exact identifiers before <Getter> can supply a removal target' -ForEach @(
        @{ Getter = 'Get-PurviewRetentionRule' }
        @{ Getter = 'Get-PurviewAutoSensitivityLabelRule' }
    ) {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            @{ value = @(@{ Identity = [guid]::Empty.ToString(); RuleId = 'rule-2'; Name = ' ' }) }
        }
        $remove = $Getter -replace '^Get-', 'Remove-'
        foreach ($invalid in ' ', [guid]::Empty.ToString()) {
            { & $Getter -Identity $invalid | & $remove -Confirm:$false } | Should -Throw '*valid rule identity*'
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly -ParameterFilter { $CmdletName -like 'Remove-*' }
    }

    It 'refuses ambiguous <Getter> identity matches unless scoped to a single policy' -ForEach @(
        @{ Getter = 'Get-PurviewRetentionRule' }
        @{ Getter = 'Get-PurviewAutoSensitivityLabelRule' }
    ) {
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            @{ value = @(@{ Name = 'Pilot'; RuleId = 'one'; Policy = 'A' }, @{ Name = 'Other'; RuleId = 'Pilot'; Policy = 'B' }) }
        }
        { & $Getter -Identity Pilot | Remove-PurviewRetentionRule -Confirm:$false } | Should -Throw '*Ambiguous rule*'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Times 0 -Exactly -ParameterFilter { $CmdletName -like 'Remove-*' }
        (& $Getter -Identity Pilot -Policy A).RuleId | Should -Be 'one'
        @(& $Getter).Count | Should -Be 2
    }

    It 'requires detailed <Field> membership to confirm changes' -ForEach @(
        @{ Field = 'ExchangeLocation' }
        @{ Field = 'SharePointLocation' }
        @{ Field = 'OneDriveLocation' }
    ) {
        $reads = [Collections.Generic.List[bool]]::new()
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Set-*') { return @{ value = @() } }
            $reads.Add($Parameters.DistributionDetail)
            $row = @{ Name = 'Pilot' }
            if ($reads.Count -gt 1) { $row[$Field] = @(@{ Name = 'current'; ImmutableIdentity = 'new' }) }
            if ($reads.Count -eq 2) { $row[$Field] += 'old' }
            @{ value = @($row) }
        }
        Mock Start-Sleep -ModuleName PurviewInternals {}
        $change = @{ "Add$Field" = 'new'; "Remove$Field" = 'old' }
        (Set-PurviewRetentionPolicy Pilot @change -PassThru -Confirm:$false).Name | Should -Be 'Pilot'
        ($reads -join ',') | Should -Be 'True,True,True'
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter { $CmdletName -like 'Set-*' }
    }

    It 'retries the read only when updating Enabled to <Wanted> with convergence <Converges>' -ForEach @(
        @{ Wanted = $true; Converges = $true }
        @{ Wanted = $false; Converges = $true }
        @{ Wanted = $true; Converges = $false }
    ) {
        $reads = [Collections.Generic.List[string]]::new()
        Mock Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals {
            if ($CmdletName -like 'Set-*') { return @{ value = @() } }
            $reads.Add($CmdletName)
            $enabled = if ($reads.Count -eq 1 -or -not $Converges) { -not $Wanted } else { $Wanted }
            @{ value = @(@{ Name = 'Pilot'; Enabled = $enabled; Comment = 'New' }) }
        }
        Mock Start-Sleep -ModuleName PurviewInternals {}
        $update = { Set-PurviewRetentionPolicy Pilot -Enabled $Wanted -Comment New -PassThru -Confirm:$false }
        if ($Converges) {
            (& $update).Enabled | Should -Be $Wanted
            $reads.Count | Should -Be 2
        } else {
            $update | Should -Throw '*could not confirm*'
            $reads.Count | Should -Be 3
        }
        Should -Invoke Invoke-PurviewAdminApiCommand -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter { $CmdletName -like 'Set-*' }
    }
}

Describe 'Mutation previews' {
    It 'honors explicit and inherited WhatIf on <Surface> and still dispatches GET' -ForEach @(
        @{ Surface = 'Portal'; Transport = 'Invoke-PurviewPortalRequest' }
        @{ Surface = 'Service'; Transport = 'Invoke-PurviewServiceRequest' }
        @{ Surface = 'Proxy'; Transport = 'Invoke-PurviewProxyRequest' }
    ) {
        Mock $Transport -ModuleName PurviewInternals { $Method }
        foreach ($verb in 'Post','Patch','Put','Delete') {
            Invoke-PurviewRestMethod -Surface $Surface -Path /example -Method $verb -WhatIf
            InModuleScope PurviewInternals -Parameters @{ Surface = $Surface; Verb = $verb } {
                param($Surface, $Verb)
                $WhatIfPreference = $true
                Invoke-PurviewRestMethod -Surface $Surface -Path /example -Method $Verb
            }
        }
        Invoke-PurviewRestMethod -Surface $Surface -Path /example -WhatIf | Should -Be 'Get'
        Should -Invoke $Transport -ModuleName PurviewInternals -Exactly -Times 1
    }

    It 'names each purge mode in the preview' {
        $manifest = Join-Path $PSScriptRoot '../../PurviewInternals/PurviewInternals.psd1'
        # WhatIf is host output, so capture it from an isolated process.
        $preview = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command {
            param($Path)
            Import-Module $Path
            & (Get-Module PurviewInternals) {
                function Invoke-PurviewAdminApiCommand { throw 'Unexpected write' }
                foreach ($mode in 'SoftDelete','HardDelete') {
                    New-PurviewComplianceSearchAction -SearchName Pilot -Action Purge -PurgeType $mode -WhatIf
                }
                New-PurviewComplianceSearchAction -SearchName Pilot -Action Purge -WhatIf
            }
        } -Args $manifest
        $LASTEXITCODE | Should -Be 0
        ($preview -join " ") | Should -Match 'service default purge type'
        ($preview -join " ") | Should -Match 'SoftDelete'
        ($preview -join " ") | Should -Match 'HardDelete'
    }
}

Describe 'Response errors and optional telemetry' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
    }

    It 'preserves <Count> communication policy rows through the registered route' -ForEach @(
        @{ Json = '[]'; Count = 0 }
        @{ Json = '[{"Name":"Pilot"}]'; Count = 1 }
    ) {
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            ConvertFrom-Json -InputObject $Json -NoEnumerate:$PreserveJsonArray
        }
        $page = Get-PurviewCommunicationCompliancePolicy -AsPage
        $page.Records.Count | Should -Be $Count
        $page.HasMorePages | Should -BeFalse
        @(Get-PurviewCommunicationCompliancePolicy).Count | Should -Be $Count
        Should -Invoke Invoke-PurviewProxyRequest -ModuleName PurviewInternals -Times 2 -Exactly -ParameterFilter { $PreserveJsonArray }
    }

    It 'rejects a missing communication policy response and accepts a real empty page' {
        Mock Get-PurviewPortalRequestHeader -ModuleName PurviewInternals { @{} }
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { $null }
        { Get-PurviewCommunicationCompliancePolicy } | Should -Throw '*Invalid Communication Compliance policy page*'
        { Get-PurviewCommunicationCompliancePolicy -AsPage } | Should -Throw '*Invalid Communication Compliance policy page*'
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ value = @() } }
        $empty = Get-PurviewCommunicationCompliancePolicy -AsPage
        $empty.Records.Count | Should -Be 0
        $empty.HasMorePages | Should -BeFalse
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @(); '@odata.nextLink' = @('not a scalar') }
        }
        { Get-PurviewCommunicationCompliancePolicy -AsPage } | Should -Throw '*Invalid Communication Compliance policy page*'
    }

    It 'separates empty results from failed <Getter> responses' -ForEach @(
        @{ Getter = 'Get-PurviewAlertPolicy' }
        @{ Getter = 'Get-PurviewAdaptiveScope' }
        @{ Getter = 'Get-PurviewInformationBarrierPolicy' }
        @{ Getter = 'Get-PurviewInformationBarrierSegment' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { @{ ErrorData = @{ ErrorMessage = 'failed' } } }
        { & $Getter } | Should -Throw '*reported an error*'
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { @{ ResultStatus = 'Failed'; ResultData = @(@{ Name = 'Pilot' }) } }
        { & $Getter } | Should -Throw '*reported an error*'
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { @{ ErrorData = @{ ErrorMessage = '' }; ResultData = @($null) } }
        @(& $Getter).Count | Should -Be 0
    }

    It 'preserves missing telemetry, invalid values and unknown audit totals' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ ComputerDnsName = 'example'; IsDlpEnabled = 'unknown'; HasDlpValidUpn = $null }
        }
        $device = Get-PurviewDevice
        $device.IsDlpEnabled | Should -BeNullOrEmpty
        $device.HasValidUpn | Should -BeNullOrEmpty
        $device.IsDefenderRealTimeProtectionEnabled | Should -BeNullOrEmpty
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ pageResult = @([pscustomobject]@{ jobId = 'job' }) } }
        $page = Get-PurviewAuditSearchResult
        $page.RecordCount | Should -Be 1
        $page.TotalCount | Should -BeNullOrEmpty
        $page.TotalPages | Should -BeNullOrEmpty
    }

    It 'rejects an error on the next device or audit page' {
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            [pscustomobject]@{ value = @([pscustomobject]@{ ComputerDnsName = 'example' }); ErrorData = @{ ErrorMessage = if ($Path -like '*pageIndex=2') { 'failed' } } }
        }
        { Get-PurviewDevice -MaxPages 2 } | Should -Throw -ErrorId 'PurviewDeviceResponseInvalid*'
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals { [pscustomobject]@{ pageResult = @(); ErrorData = @{ ErrorMessage = 'failed' } } }
        { Get-PurviewAuditSearchResult -ContinuationToken example } | Should -Throw -ErrorId 'PurviewAuditSearchResponseInvalid*'
    }
}

Describe 'Communication Compliance response validation' {
    BeforeEach {
        Mock Get-PurviewPageHeader -ModuleName PurviewInternals { @{} }
    }

    It 'rejects explicit failures before <Command> can emit placeholder data' -ForEach @(
        @{ Command = 'Get-PurviewCommunicationComplianceNoticeTemplate' }
        @{ Command = 'Get-PurviewCommunicationComplianceSetting' }
        @{ Command = 'Get-PurviewCommunicationComplianceServiceSetting' }
        @{ Command = 'Test-PurviewCommunicationComplianceCapability' }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ ErrorData = @{ ErrorMessage = 'failed' }; value = @() }
        }
        { & $Command } | Should -Throw '*Communication Compliance service error*' -ErrorId 'PurviewCommunicationResponseInvalid*'
    }

    It 'treats embedded JSON in a setting as data' {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{ SettingType = 'Privacy'; Value = '{"error":"a configuration value"}' }
        }
        (Get-PurviewCommunicationComplianceSetting -SettingType Privacy).ParsedValue.error | Should -Be 'a configuration value'
    }

    It 'preserves empty and singleton template lists and rejects malformed entries' {
        $fixture = @{}
        Mock Invoke-PurviewProxyRequest -ModuleName PurviewInternals {
            ConvertFrom-Json -InputObject $fixture.Json -NoEnumerate:$PreserveJsonArray
        }
        foreach ($fixtureJson in '[]', '{"value":[]}') {
            $fixture.Json = $fixtureJson
            @(Get-PurviewCommunicationComplianceNoticeTemplate).Count | Should -Be 0
        }
        $fixture.Json = '[{"Name":"Pilot"}]'
        (Get-PurviewCommunicationComplianceNoticeTemplate).Name | Should -BeExactly 'Pilot'
        foreach ($fixtureJson in 'null', '{"value":[null]}', '{"value":"bad"}', '[1]') {
            $fixture.Json = $fixtureJson
            { Get-PurviewCommunicationComplianceNoticeTemplate } | Should -Throw -ErrorId 'PurviewCollectionResponseInvalid*'
        }
    }
}

Describe 'Graph collection page boundary' {
    It 'returns a complete 1000-page collection but emits nothing if another page is required' {
        InModuleScope PurviewInternals {
            $original = (Get-Command Invoke-PurviewProxyRequest).ScriptBlock
            & {
                # A local transport stub keeps the full walk offline without 2,000 mock invocations.
                function Invoke-PurviewProxyRequest {
                    param($Uri)
                    $number = [int]($Uri -split '=')[-1]
                    $response = [pscustomobject]@{ value = @([pscustomobject]@{ id = $number }) }
                    if ($number -lt $lastPage) {
                        $response | Add-Member '@odata.nextLink' ("https://graph.microsoft.com/v1.0/directoryRoles?page=" + ($number + 1))
                    }
                    $response
                }

                $lastPage = 1000
                $first = Invoke-PurviewProxyRequest -Uri 'https://graph.microsoft.com/v1.0/directoryRoles?page=1'
                $rows = @(Resolve-PurviewGraphCollection -Collection directoryRoles -Response $first)
                $rows.Count | Should -Be 1000
                $rows[-1].id | Should -Be 1000

                $lastPage = 1001
                $emitted = [Collections.Generic.List[object]]::new()
                {
                    Resolve-PurviewGraphCollection -Collection directoryRoles -Response $first |
                        ForEach-Object { $emitted.Add($_) }
                } | Should -Throw '*page limit*' -ErrorId 'PurviewGraphContinuationResponseInvalid*'
                $emitted.Count | Should -Be 0
            }
            [object]::ReferenceEquals((Get-Command Invoke-PurviewProxyRequest).ScriptBlock, $original) | Should -BeTrue
        }
    }
}
