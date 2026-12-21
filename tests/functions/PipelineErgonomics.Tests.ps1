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
