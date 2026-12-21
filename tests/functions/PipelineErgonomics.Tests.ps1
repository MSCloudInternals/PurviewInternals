Describe 'Purview entity mutations through the pipeline' {
    Context '<Getter> | <Mutator>' -ForEach @(
        @{ Getter = 'Get-PurviewDlpCompliancePolicy'; Mutator = 'Remove-PurviewDlpCompliancePolicy'; Route = 'GetDlpCompliancePolicy'; Backend = 'Remove-DlpCompliancePolicy'; Key = 'Name' }
        @{ Getter = 'Get-PurviewDlpComplianceRule'; Mutator = 'Remove-PurviewDlpComplianceRule'; Route = 'GetDlpComplianceRule'; Backend = 'Remove-DlpComplianceRule'; Key = 'DisplayName' }
        @{ Getter = 'Get-PurviewAdaptiveScope'; Mutator = 'Remove-PurviewAdaptiveScope'; Route = 'GetPurviewAdaptiveScope'; Backend = 'Remove-AdaptiveScope'; Key = 'ImmutableId' }
        @{ Getter = 'Get-PurviewInformationBarrierSegment'; Mutator = 'Remove-PurviewInformationBarrierSegment'; Route = 'GetPurviewInformationBarrierSegment'; Backend = 'Remove-OrganizationSegment'; Key = 'ExoSegmentId' }
        @{ Getter = 'Get-PurviewInformationBarrierPolicy'; Mutator = 'Remove-PurviewInformationBarrierPolicy'; Route = 'GetPurviewInformationBarrierPolicy'; Backend = 'Remove-InformationBarrierPolicy'; Key = 'ExoPolicyId'; State = 'Inactive' }
        @{ Getter = 'Get-PurviewInformationBarrierPolicy'; Mutator = 'Disable-PurviewInformationBarrierPolicy'; Route = 'GetPurviewInformationBarrierPolicy'; Backend = 'Set-InformationBarrierPolicy'; Key = 'ExoPolicyId'; State = 'Active' }
    ) {
        It 'processes <Count> record(s), preview = <Preview>' -ForEach @(
            @{ Count = 1; Preview = $false }
            @{ Count = 2; Preview = $false }
            @{ Count = 2; Preview = $true }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Getter = $Getter; Mutator = $Mutator; Route = $Route; Backend = $Backend
                Key = $Key; State = $State; Count = $Count; Preview = $Preview
            } {
                $records = foreach ($index in 1..$Count) {
                    $record = [ordered]@{ Name = "Target $index"; State = $State }
                    $record[$Key] = if ($Key -in 'Name', 'DisplayName') { "Target $index" } else { "id-$index" }
                    [pscustomobject]$record
                }
                $expectedIdentities = if ($Getter -eq 'Get-PurviewAdaptiveScope') { $records.Name } else { $records.$Key }
                $script:pipelineRecords = @($records)
                $script:pipelineWrites = [System.Collections.Generic.List[object]]::new()

                Mock Get-PurviewPageHeader { @{} }
                Mock Invoke-PurviewRegisteredRoute { throw "Unexpected route $Name" }
                Mock Invoke-PurviewRegisteredRoute { [pscustomobject]@{ ResultData = $script:pipelineRecords } } -ParameterFilter { $Name -eq $Route }
                Mock Invoke-PurviewAdminApiCommand {
                    $script:pipelineWrites.Add(@{ Command = $CmdletName; Identity = $Parameters.Identity; State = $Parameters.State })
                    [pscustomobject]@{ value = @() }
                }

                try {
                    & $Getter | & $Mutator -WhatIf:$Preview -Confirm:$false -ErrorAction Stop
                    if ($Preview) {
                        $script:pipelineWrites | Should -BeNullOrEmpty
                    }
                    else {
                        $script:pipelineWrites | Should -HaveCount $Count
                        @($script:pipelineWrites.Identity) | Should -Be @($expectedIdentities)
                        @($script:pipelineWrites.Command | Select-Object -Unique) | Should -Be @($Backend)
                        if ($Mutator -like 'Disable-*') {
                            @($script:pipelineWrites.State | Select-Object -Unique) | Should -Be @('Inactive')
                        }
                    }
                }
                finally {
                    Remove-Variable pipelineRecords, pipelineWrites -Scope Script
                }
            }
        }
    }

    It 'uses the bound DLP identity and forwards explicit changes and PassThru for each record' {
        Mock Invoke-PurviewDlpComplianceChange { [pscustomobject]@{ Identity = $ReadbackIdentity } } -ModuleName PurviewInternals
        $result = [pscustomobject]@{ PolicyId = 'first' }, [pscustomobject]@{ Name = 'second' } |
            Set-PurviewDlpCompliancePolicy -Priority 0 -Confirm:$false -PassThru -ErrorAction Stop

        $result.Identity | Should -Be @('first', 'second')
        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 2 -ParameterFilter {
            $CmdletName -eq 'Set-DlpCompliancePolicy' -and $PassThru -and $Parameters.Identity -eq $ReadbackIdentity -and
                $Parameters.Contains('Priority') -and $Parameters.Priority -eq 0
        }
    }

    It 'preserves positional identity and tenant arguments on DLP removals' {
        Mock Invoke-PurviewDlpComplianceChange {} -ModuleName PurviewInternals

        Remove-PurviewDlpCompliancePolicy 'policy-id' 'tenant-test' -Confirm:$false
        Remove-PurviewDlpComplianceRule 'rule-id' 'tenant-test' -Confirm:$false

        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Remove-DlpCompliancePolicy' -and $Parameters.Identity -eq 'policy-id' -and $TenantId -eq 'tenant-test'
        }
        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $CmdletName -eq 'Remove-DlpComplianceRule' -and $Parameters.Identity -eq 'rule-id' -and $TenantId -eq 'tenant-test'
        }
    }

    It 'accepts individual DLP records and both response property names in the same pipeline' {
        Mock Invoke-PurviewDlpComplianceChange {} -ModuleName PurviewInternals
        [pscustomobject]@{ RuleId = 'by-id' },
        [pscustomobject]@{ value = @([pscustomobject]@{ Name = 'by-name' }) },
        [pscustomobject]@{ ResultData = @([pscustomobject]@{ DisplayName = 'by-display-name' }) },
        [pscustomobject]@{ ResultData = @() } |
            Remove-PurviewDlpComplianceRule -Confirm:$false -ErrorAction Stop

        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 3
        foreach ($identity in 'by-id', 'by-name', 'by-display-name') {
            Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                $Parameters.Identity -eq $identity
            }
        }
    }
}

Describe 'Endpoint DLP mutations through the pipeline' {
    Context 'removing <Entity> records' -ForEach @(
        @{ Entity = 'EndpointDlpUnallowedApplication'; WireProperty = 'EndpointDlpGlobalSettingsPsws'; Row = @{ Setting = 'UnallowedApp'; Value = 'Target[X]'; Executable = 'target.exe' } }
        @{ Entity = 'EndpointDlpUnallowedBrowser'; WireProperty = 'EndpointDlpGlobalSettingsPsws'; Row = @{ Setting = 'UnallowedBrowser'; Value = 'Target[X]'; Executable = 'target.exe' } }
        @{ Entity = 'EndpointDlpPathExclusion'; WireProperty = 'EndpointDlpGlobalSettingsPsws'; Row = @{ Setting = 'PathExclusion'; Value = 'C:\Target[X]' }; GetterArguments = @{ Platform = 'Windows' } }
        @{ Entity = 'EndpointDlpCloudServiceDomain'; WireProperty = 'EndpointDlpGlobalSettingsPsws'; Row = @{ Setting = 'CloudAppRestrictionList'; Value = 'Target.example' } }
        @{ Entity = 'EndpointDlpApplicationGroup'; WireProperty = 'DlpAppGroupsPsws'; Row = @{ Name = 'Target'; Apps = @() } }
        @{ Entity = 'EndpointDlpFileExtensionGroup'; WireProperty = 'DlpExtensionGroups'; Row = @{ groupName = 'Target'; extensions = @('txt') } }
        @{ Entity = 'EndpointDlpPrinterGroup'; WireProperty = 'DlpPrinterGroups'; Row = @{ groupName = 'Target'; printers = @() } }
        @{ Entity = 'RemovableMediaGroup'; WireProperty = 'DlpRemovableMediaGroups'; Row = @{ groupName = 'Target'; removableMedia = @() } }
    ) {
        It 'processes <Count> record(s), preview = <Preview>' -ForEach @(
            @{ Count = 1; Preview = $false }
            @{ Count = 2; Preview = $false }
            @{ Count = 2; Preview = $true }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Entity = $Entity; WireProperty = $WireProperty; Row = $Row; GetterArguments = $GetterArguments ?? @{}
                Count = $Count; Preview = $Preview
            } {
                $rows = @(foreach ($index in 1..$Count) {
                    (($Row | ConvertTo-Json -Compress) -creplace 'Target', "Target$index") -creplace 'target.exe', "target$index.exe"
                })
                $script:pipelinePolicyConfig = [pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @() }
                $script:pipelineRemaining = [System.Collections.Generic.List[int]]::new()

                if ($WireProperty -like '*Psws') {
                    Add-Member -InputObject $script:pipelinePolicyConfig -NotePropertyName $WireProperty -NotePropertyValue $rows -Force
                }
                else {
                    $groupJson = '{"groups":[' + ($rows -join ',') + ']}'
                    Add-Member -InputObject $script:pipelinePolicyConfig -NotePropertyName $WireProperty -NotePropertyValue $groupJson
                }

                Mock Get-PurviewPageHeader { @{} }
                Mock Invoke-PurviewRegisteredRoute {
                    [pscustomobject]@{ ResultData = @($script:pipelinePolicyConfig) }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' }
                Mock Invoke-PurviewAdminApiCommand {
                    $script:pipelinePolicyConfig = [pscustomobject]$Parameters
                    $remaining = if ($WireProperty -like '*Psws') {
                        @($Parameters[$WireProperty]).Count
                    }
                    else {
                        @((ConvertFrom-Json $Parameters[$WireProperty]).groups).Count
                    }
                    $script:pipelineRemaining.Add($remaining)
                    [pscustomobject]@{ value = @() }
                } -ParameterFilter { $CmdletName -eq 'Set-PolicyConfig' }
                Mock Start-Sleep { throw 'Expected the removal to be visible immediately.' }

                try {
                    & "Get-Purview$Entity" @GetterArguments |
                        & "Remove-Purview$Entity" -WhatIf:$Preview -Confirm:$false -ErrorAction Stop

                    if ($Preview) {
                        $script:pipelineRemaining | Should -BeNullOrEmpty
                        Should -Invoke Invoke-PurviewRegisteredRoute -Exactly -Times ($Count + 1)
                    }
                    else {
                        @($script:pipelineRemaining) | Should -Be @(($Count - 1)..0)
                        @(& "Get-Purview$Entity" @GetterArguments) | Should -HaveCount 0
                    }
                }
                finally {
                    Remove-Variable pipelinePolicyConfig, pipelineRemaining -Scope Script
                }
            }
        }
    }

    It 'binds endpoint settings independently for each piped object' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @() }) }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand { [pscustomobject]@{ value = @() } }

            [pscustomobject]@{ Enabled = $true }, [pscustomobject]@{ BandwidthLimitEnabled = $true } |
                Set-PurviewEndpointDlpAdvancedClassificationSetting -Confirm:$false -ErrorAction Stop

            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 2
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $Parameters.EndpointDlpGlobalSettingsPsws.Count -eq 1 -and
                    (ConvertFrom-Json $Parameters.EndpointDlpGlobalSettingsPsws[0]).Setting -eq 'BandwidthLimitEnabled'
            }
        }
    }
}

Describe 'DLP compliance pipeline input validation' {
    Context '<Mutator>' -ForEach @(
        @{ Mutator = 'Remove-PurviewDlpCompliancePolicy'; Arguments = @{} }
        @{ Mutator = 'Remove-PurviewDlpComplianceRule'; Arguments = @{} }
        @{ Mutator = 'Set-PurviewDlpCompliancePolicy'; Arguments = @{ AdditionalParameters = @{ DisplayName = 'new' } } }
        @{ Mutator = 'Set-PurviewDlpComplianceRule'; Arguments = @{ AdditionalParameters = @{ DisplayName = 'new' } } }
    ) {
        BeforeEach {
            Mock Invoke-PurviewDlpComplianceChange {} -ModuleName PurviewInternals
        }

        It 'rejects an envelope with identity properties before dispatch' {
            $ambiguous = [pscustomobject]@{
                Name = 'outer'
                ResultData = @([pscustomobject]@{ Name = 'inner' })
            }
            { $ambiguous | & $Mutator @Arguments -Confirm:$false -ErrorAction Stop } |
                Should -Throw '*Ambiguous DLP input*'
            Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'rejects a <Property> collection through <Invocation> before dispatch' -ForEach @(
            @{ Property = 'ResultData'; Invocation = 'a single array piped as one object' }
            @{ Property = 'ResultData'; Invocation = 'an explicit single-item array' }
            @{ Property = 'ResultData'; Invocation = 'an explicit mixed array' }
            @{ Property = 'value'; Invocation = 'a single array piped as one object' }
            @{ Property = 'value'; Invocation = 'an explicit single-item array' }
            @{ Property = 'value'; Invocation = 'an explicit mixed array' }
        ) {
            $good = [pscustomobject]@{ Name = 'valid' }
            $bad = [pscustomobject]@{ Name = 'ambiguous'; $Property = @($good) }
            {
                switch ($Invocation) {
                    'a single array piped as one object' { ,@($bad) | & $Mutator @Arguments -Confirm:$false -ErrorAction Stop }
                    'an explicit single-item array' { & $Mutator @Arguments -InputObject @($bad) -Confirm:$false -ErrorAction Stop }
                    'an explicit mixed array' { & $Mutator @Arguments -InputObject @($good, $bad) -Confirm:$false -ErrorAction Stop }
                }
            } | Should -Throw '*Supply a single DLP record or response envelope*'
            Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'validates all envelope records before dispatching any mutation' {
            $envelope = [pscustomobject]@{
                ResultData = @(
                    [pscustomobject]@{ Name = 'valid' }
                    [pscustomobject]@{ Name = 'ambiguous'; value = @([pscustomobject]@{ Name = 'nested' }) }
                )
            }
            { $envelope | & $Mutator @Arguments -Confirm:$false -ErrorAction Stop } |
                Should -Throw '*nested envelopes*'
            Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 0
        }

        It 'falls back to Guid for both an individual record and records in an envelope' {
            $record = [pscustomobject]@{ Identity = $null; Guid = 'filtered-guid'; Name = 'filtered-name' }
            $envelope = [pscustomobject]@{
                value = @([pscustomobject]@{ Identity = ' '; Guid = 'envelope-guid'; Name = 'envelope-name' })
            }
            $record, $envelope | & $Mutator @Arguments -Confirm:$false -ErrorAction Stop

            Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 2
            foreach ($identity in 'filtered-guid', 'envelope-guid') {
                Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
                    $Parameters.Identity -eq $identity -and
                        ($Mutator -like 'Remove-*' -or $Parameters.DisplayName -ceq 'new')
                }
            }
        }

    }

    It '<Mutator> preserves DisplayName updates with a direct identity' -ForEach @(
        @{ Mutator = 'Set-PurviewDlpCompliancePolicy' }
        @{ Mutator = 'Set-PurviewDlpComplianceRule' }
    ) {
        Mock Invoke-PurviewDlpComplianceChange {} -ModuleName PurviewInternals
        & $Mutator -Identity 'direct-id' -AdditionalParameters @{ DisplayName = 'new' } -Confirm:$false -ErrorAction Stop
        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 1 -ParameterFilter {
            $Parameters.Identity -eq 'direct-id' -and $Parameters.DisplayName -ceq 'new'
        }
    }
}

Describe 'Endpoint DLP group name matching' {
    Context '<Entity>' -ForEach @(
        @{ Entity = 'ApplicationGroup'; StateProperty = 'ApplicationGroups'; NameProperty = 'Name' }
        @{ Entity = 'FileExtensionGroup'; StateProperty = 'FileExtensionGroups'; NameProperty = 'groupName' }
        @{ Entity = 'PrinterGroup'; StateProperty = 'PrinterGroups'; NameProperty = 'groupName' }
    ) {
        It '<Scenario> selects the right group' -ForEach @(
            @{ Scenario = 'Pipeline'; Expected = 'Ops1'; Preview = $false }
            @{ Scenario = 'Pipeline WhatIf'; Expected = 'Ops1'; Preview = $true }
            @{ Scenario = 'Explicit wildcard'; Expected = 'Ops[1]'; Preview = $false }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Entity = $Entity; StateProperty = $StateProperty; NameProperty = $NameProperty
                Scenario = $Scenario; Expected = $Expected; Preview = $Preview
            } {
                Mock Get-PurviewPageHeader { @{} }
                Mock Get-PurviewPolicyConfigState {
                    [pscustomobject]@{
                        $StateProperty = @(
                            [pscustomobject]@{ $NameProperty = 'Ops[1]' }
                            [pscustomobject]@{ $NameProperty = 'Ops1' }
                        )
                    }
                }
                Mock Get-PurviewPolicyConfigMutationParameter { @{} }
                Mock Invoke-PurviewAdminApiCommand {}

                if ($Scenario -eq 'Explicit wildcard') {
                    & "Remove-PurviewEndpointDlp$Entity" -Name 'Ops?' -Confirm:$false -ErrorAction Stop
                }
                else {
                    [pscustomobject]@{ Name = 'Ops[1]' } |
                        & "Remove-PurviewEndpointDlp$Entity" -WhatIf:$Preview -Confirm:$false -ErrorAction Stop
                }

                Should -Invoke Get-PurviewPolicyConfigMutationParameter -Exactly -Times 1 -ParameterFilter {
                    $remaining = if ($StateProperty -eq 'ApplicationGroups') { $ApplicationGroups }
                    elseif ($StateProperty -eq 'FileExtensionGroups') { $FileExtensionGroups }
                    else { $PrinterGroups }
                    @($remaining).Count -eq 1 -and $remaining.$NameProperty -ceq $Expected
                }
                Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times ([int](-not $Preview))
            }
        }
    }
}

Describe 'Nullable Endpoint DLP pipeline settings' {
    It '<Entity> round-trips a getter projection with unspecified optional values' -ForEach @(
        @{
            Entity = 'AdvancedClassificationSetting'
            WireRow = '{"Setting":"AdvancedClassificationEnabled","Value":"true"}'
            Missing = @('BandwidthLimitEnabled', 'DailyBandwidthLimitInMb')
        }
        @{
            Entity = 'AlwaysOnDiagnosticsSetting'
            WireRow = '{"Setting":"TraceEventMonitoringEnabled","Value":"true"}'
            Missing = @('RetentionDays', 'MaximumStoragePerDeviceInMb')
        }
        @{
            Entity = 'EvidenceCollectionSetting'
            WireRow = '{"Setting":"EvidenceStoreSettings","Value":{"FileEvidenceIsEnabled":true}}'
            Missing = @('RetentionDays')
        }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Entity = $Entity; WireRow = $WireRow; Missing = $Missing } {
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{
                    ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($WireRow) })
                }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            $projection = & "Get-PurviewEndpointDlp$Entity"
            $projection.Enabled | Should -BeTrue
            foreach ($property in $Missing) {
                $projection.$property | Should -BeNullOrEmpty
            }
            $result = & "Get-PurviewEndpointDlp$Entity" |
                & "Set-PurviewEndpointDlp$Entity" -PassThru -Confirm:$false -ErrorAction Stop
            $result.Enabled | Should -BeTrue
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 0
        }
    }

    It 'round-trips an already disabled bandwidth limit without adding a cap' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ ResultData = @([pscustomobject]@{
                    EndpointDlpGlobalSettingsPsws = @(
                        '{"Setting":"AdvancedClassificationEnabled","Value":"true"}'
                        '{"Setting":"BandwidthLimitEnabled","Value":"false"}'
                    )
                }) }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            Get-PurviewEndpointDlpAdvancedClassificationSetting |
                Set-PurviewEndpointDlpAdvancedClassificationSetting -Confirm:$false -ErrorAction Stop
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 0
        }
    }

    It 'clears an active bandwidth cap when explicitly disabling the limit' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ ResultData = @([pscustomobject]@{
                    EndpointDlpGlobalSettingsPsws = @(
                        '{"Setting":"AdvancedClassificationEnabled","Value":"true"}'
                        '{"Setting":"BandwidthLimitEnabled","Value":"true"}'
                        '{"Setting":"DailyBandwidthLimitInMB","Value":"777"}'
                    )
                }) }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}

            Set-PurviewEndpointDlpAdvancedClassificationSetting -BandwidthLimitEnabled $false -Confirm:$false -ErrorAction Stop
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $rows = $Parameters.EndpointDlpGlobalSettingsPsws | ForEach-Object { ConvertFrom-Json $_ }
                ($rows | Where-Object Setting -eq 'BandwidthLimitEnabled').Value -eq 'false' -and
                    ($rows | Where-Object Setting -eq 'DailyBandwidthLimitInMB').Value -eq '0'
            }
        }
    }

    It 'keeps explicit bandwidth values for the next record after a disabled record' {
        InModuleScope PurviewInternals {
            Mock Get-PurviewPageHeader { @{} }
            Mock Invoke-PurviewRegisteredRoute {
                [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @() }) }
            } -ParameterFilter { $Name -eq 'GetDlpSetting' }
            Mock Invoke-PurviewAdminApiCommand {}
            Mock Wait-PurviewPolicyConfigReadback {}

            [pscustomobject]@{ Enabled = $false }, [pscustomobject]@{ Enabled = $true } |
                Set-PurviewEndpointDlpAdvancedClassificationSetting -BandwidthLimitEnabled $true -DailyBandwidthLimitInMb 777 -Confirm:$false -ErrorAction Stop

            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $rows = $Parameters.EndpointDlpGlobalSettingsPsws | ForEach-Object { ConvertFrom-Json $_ }
                ($rows | Where-Object Setting -eq 'AdvancedClassificationEnabled').Value -eq 'false' -and
                    ($rows | Where-Object Setting -eq 'BandwidthLimitEnabled').Value -eq 'false' -and
                    ($rows | Where-Object Setting -eq 'DailyBandwidthLimitInMB').Value -eq '0'
            }
            Should -Invoke Invoke-PurviewAdminApiCommand -Exactly -Times 1 -ParameterFilter {
                $rows = $Parameters.EndpointDlpGlobalSettingsPsws | ForEach-Object { ConvertFrom-Json $_ }
                ($rows | Where-Object Setting -eq 'AdvancedClassificationEnabled').Value -eq 'true' -and
                    ($rows | Where-Object Setting -eq 'BandwidthLimitEnabled').Value -eq 'true' -and
                    ($rows | Where-Object Setting -eq 'DailyBandwidthLimitInMB').Value -eq '777'
            }
        }
    }
}

Describe 'DLP policy removal previews' {
    It 'accepts the getter output with Raw = <Raw>' -ForEach @(
        @{ Raw = $false }
        @{ Raw = $true }
    ) {
        Mock Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals {
            [pscustomobject]@{
                ResultData = @(
                    [pscustomobject]@{ Name = 'First policy' }
                    [pscustomobject]@{ Name = 'Second policy' }
                )
                TotalResultCount = 2
            }
        } -ParameterFilter { $Name -eq 'GetDlpCompliancePolicy' }
        Mock Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals { throw 'Unexpected write' }

        Get-PurviewDlpCompliancePolicy -Raw:$Raw |
            Remove-PurviewDlpCompliancePolicy -WhatIf -ErrorAction Stop

        Should -Invoke Invoke-PurviewRegisteredRoute -ModuleName PurviewInternals -Exactly -Times 1
        Should -Invoke Invoke-PurviewDlpComplianceChange -ModuleName PurviewInternals -Exactly -Times 0
    }
}
