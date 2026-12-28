Describe 'Endpoint DLP cap write confirmation' {
    Context '<Parameter>' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpAdvancedClassificationSetting'; Parameter = 'DailyBandwidthLimitInMb'; Row = 'DailyBandwidthLimitInMB'; Referer = 'EndpointDlpSettings' }
        @{ Command = 'Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting'; Parameter = 'MaximumStoragePerDeviceInMb'; Row = 'TraceFolderSizeLimitInMb'; Referer = 'DeviceDiagnosticsSettings' }
    ) {
        It 'handles <Scenario> with one preflight snapshot and bounded readback' -ForEach @(
            @{ Scenario = 'immediate persistence without PassThru'; MatchAt = 1; PassThru = $false; Writes = 1; Reads = 2 }
            @{ Scenario = 'delayed persistence with PassThru'; MatchAt = 3; PassThru = $true; Writes = 1; Reads = 4 }
            @{ Scenario = 'a persisted cap with a leading plus'; MatchAt = 1; SavedValue = '+1100'; PassThru = $true; Writes = 1; Reads = 2 }
            @{ Scenario = 'a duplicate cap before persistence'; MatchAt = 2; Duplicate = $true; PassThru = $true; Writes = 1; Reads = 3 }
            @{ Scenario = 'persistent stale readback'; MatchAt = 6; PassThru = $false; Writes = 1; Reads = 6 }
            @{ Scenario = 'an identical numeric cap'; Baseline = '01100'; PassThru = $false; Writes = 0; Reads = 1 }
            @{ Scenario = 'a matching value stored as a one-element array'; Baseline = '1100'; ArrayBaseline = $true; MatchAt = 2; PassThru = $true; Writes = 1; Reads = 3 }
            @{ Scenario = 'WhatIf'; WhatIf = $true; PassThru = $true; Writes = 0; Reads = 2 }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Command = $Command; Parameter = $Parameter; Row = $Row; Referer = $Referer
                MatchAt = $MatchAt; PassThru = $PassThru; Baseline = $Baseline; WhatIf = $WhatIf
                Writes = $Writes; Reads = $Reads; Duplicate = $Duplicate; SavedValue = $SavedValue; ArrayBaseline = $ArrayBaseline
            } {
                $script:capWrite = $null
                $script:capReadbacks = 0
                $script:capMatchAt = $MatchAt
                $script:capSavedValue = if ($SavedValue) { $SavedValue } else { '1100' }
                $script:capDuplicate = $Duplicate
                $script:capRow = $Row
                $script:capBaseline = if ($Baseline) { $Baseline } else { '1000' }
                $script:capArrayBaseline = $ArrayBaseline
                $script:capSiblings = @(
                    '{"Setting":"BandwidthLimitEnabled","Value":"FALSE","Extra":"preserve"}'
                    '{"Setting":"AdvancedClassificationEnabled","Value":"TRUE"}'
                    '{"Setting":"TraceEventMonitoringEnabled","Value":"FALSE"}'
                    '{"Setting":"TraceFileRetentionInDays","Value":"090"}'
                    '{"Setting":"AuditFileActivity","Value":"true"}'
                    '{}'
                )
                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    if ($null -ne $script:capWrite) {
                        $script:capReadbacks++
                    }
                    $persisted = $script:capReadbacks -ge $script:capMatchAt -and $script:capWrite
                    $value = if ($persisted) { $script:capSavedValue } else { $script:capBaseline }
                    if ($script:capArrayBaseline -and -not $persisted) {
                        $value = @($value)
                    }
                    $row = [ordered]@{ Setting = $script:capRow; Value = $value; Extra = 'cap metadata' } | ConvertTo-Json -Compress
                    $rows = @(
                        if ($script:capDuplicate -and $script:capReadbacks -eq 1) {
                            $row.Replace('"1000"', '"1100"')
                        }
                        $row
                    )
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            EndpointDlpGlobalSettingsPsws = $rows + $script:capSiblings
                            WhenChangedUTC = '2026-01-02T03:04:05Z'
                        })
                    }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
                Mock Invoke-PurviewAdminApiCommand {
                    $script:capWrite = $Parameters
                    [pscustomobject]@{ value = @() }
                }

                $arguments = @{ TenantId = 'tenant-test'; Confirm = $false; WhatIf = [bool]$WhatIf; PassThru = [bool]$PassThru }
                $arguments[$Parameter] = 1100
                if ($MatchAt -gt 5) {
                    { & $Command @arguments } | Should -Throw -ErrorId 'PurviewEndpointDlpWriteUnconfirmed' -ExpectedMessage '*after 5 attempts*'
                }
                else {
                    $result = @(& $Command @arguments)
                    if ($PassThru) {
                        $result | Should -HaveCount 1
                        $result[0].$Parameter | Should -Be $(if ($WhatIf) { 1000 } else { 1100 })
                    }
                    else {
                        $result | Should -HaveCount 0
                    }
                }

                Should -Invoke Invoke-PurviewRegisteredRoute -Exactly $Reads -ParameterFilter { $TenantId -eq 'tenant-test' }
                Should -Invoke Invoke-PurviewAdminApiCommand -Exactly $Writes
                if ($Writes) {
                    $expectedReferer = "/settings/application-settings/datalossprevention?settingid=$Referer"
                    Should -Invoke Invoke-PurviewAdminApiCommand -Exactly 1 -ParameterFilter {
                        $CmdletName -eq 'Set-PolicyConfig' -and $RefererPath -eq $expectedReferer -and $TenantId -eq 'tenant-test'
                    }
                    $script:capWrite.ConcurrencyToken | Should -BeExactly '2026-01-02T03:04:05Z'
                    $rows = $script:capWrite.EndpointDlpGlobalSettingsPsws
                    $rows | Should -HaveCount ($script:capSiblings.Count + 1)
                    $cap = @($rows | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object Setting -eq $Row)
                    $cap | Should -HaveCount 1
                    $cap[0].Setting | Should -BeExactly $Row
                    $cap[0].Value | Should -BeExactly '1100'
                    $cap[0].Extra | Should -BeExactly 'cap metadata'
                    ($rows[1..($rows.Count - 1)] -join ',') | Should -BeExactly ($script:capSiblings -join ',')
                }
            }
        }
    }
    Context 'cap and <SiblingRow>' -ForEach @(
        @{
            Command = 'Set-PurviewEndpointDlpAdvancedClassificationSetting'
            Arguments = @{ DailyBandwidthLimitInMb = 1100; Enabled = $false; BandwidthLimitEnabled = $true }
            CapRow = 'DailyBandwidthLimitInMB'; CapValue = '0'; CapProperty = 'DailyBandwidthLimitInMb'
            SiblingRow = 'AdvancedClassificationEnabled'; StaleValue = 'true'; SavedValue = 'false'; SiblingProperty = 'Enabled'
            OtherRow = 'BandwidthLimitEnabled'; OtherValue = 'false'
        }
        @{
            Command = 'Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting'
            Arguments = @{ MaximumStoragePerDeviceInMb = 1100; RetentionDays = 60; Enabled = $true }
            CapRow = 'TraceFolderSizeLimitInMB'; CapValue = '1100'; CapProperty = 'MaximumStoragePerDeviceInMb'
            SiblingRow = 'TraceFileRetentionInDays'; StaleValue = '90'; SavedValue = '+60'; SiblingProperty = 'RetentionDays'
            OtherRow = 'TraceEventMonitoringEnabled'; OtherValue = 'true'
        }
    ) {
        It 'handles <Scenario> after the effective cap already matches' -ForEach @(
            @{ Scenario = 'delayed sibling persistence'; Persist = $true }
            @{ Scenario = 'a persistently stale sibling'; Persist = $false }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Command = $Command; Arguments = $Arguments; Persist = $Persist
                CapRow = $CapRow; CapValue = $CapValue; CapProperty = $CapProperty
                SiblingRow = $SiblingRow; StaleValue = $StaleValue; SavedValue = $SavedValue; SiblingProperty = $SiblingProperty
                OtherRow = $OtherRow; OtherValue = $OtherValue
            } {
                $script:mixedWrite = $null
                $script:mixedReadbacks = 0
                $script:mixedSnapshots = @(
                    @{ Cap = $CapValue; Sibling = @($StaleValue); Other = $OtherValue }
                    @{ Cap = '1000'; Sibling = @($SavedValue); Other = $OtherValue }
                    @{ Cap = $CapValue; Sibling = @($SavedValue, $StaleValue); Other = $OtherValue }
                    @{ Cap = $CapValue; Sibling = @($SavedValue); Other = 'invalid' }
                    @{ Cap = $CapValue; Sibling = @($SavedValue); Other = $OtherValue }
                )
                $script:mixedPersist = $Persist
                $script:mixedCapRow = $CapRow
                $script:mixedSiblingRow = $SiblingRow
                $script:mixedOtherRow = $OtherRow
                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    $snapshot = $script:mixedSnapshots[0]
                    if ($null -ne $script:mixedWrite) {
                        $script:mixedReadbacks++
                        if ($script:mixedPersist) {
                            $snapshot = $script:mixedSnapshots[$script:mixedReadbacks - 1]
                        }
                    }
                    $rows = @(
                        @{ Setting = $script:mixedCapRow; Value = $snapshot.Cap } | ConvertTo-Json -Compress
                        foreach ($value in $snapshot.Sibling) {
                            @{ Setting = $script:mixedSiblingRow; Value = $value } | ConvertTo-Json -Compress
                        }
                        @{ Setting = $script:mixedOtherRow; Value = $snapshot.Other } | ConvertTo-Json -Compress
                    )
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $rows })
                    }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' }
                Mock Invoke-PurviewAdminApiCommand { $script:mixedWrite = $Parameters }

                if ($Persist) {
                    $result = @(& $Command @Arguments -Confirm:$false -PassThru)
                    $result | Should -HaveCount 1
                    $result[0].$CapProperty | Should -Be ([int]$CapValue)
                    $result[0].$SiblingProperty | Should -Be $(if ($SiblingProperty -eq 'Enabled') { $false } else { 60 })
                }
                else {
                    { & $Command @Arguments -Confirm:$false } |
                        Should -Throw -ErrorId 'PurviewEndpointDlpWriteUnconfirmed' -ExpectedMessage '*after 5 attempts*'
                }

                Should -Invoke Invoke-PurviewRegisteredRoute -Exactly 6
                Should -Invoke Invoke-PurviewAdminApiCommand -Exactly 1
                $outgoing = @($script:mixedWrite.EndpointDlpGlobalSettingsPsws | ForEach-Object { $_ | ConvertFrom-Json })
                ($outgoing | Where-Object Setting -eq $CapRow).Value | Should -BeExactly $CapValue
                ($outgoing | Where-Object Setting -eq $OtherRow).Value | Should -BeExactly $OtherValue
            }
        }
    }
}

Describe 'Mixed Endpoint DLP cap writes use one baseline' {
    It 'preserves <Untargeted> and retries readback when the second GET omits it' -ForEach @(
        @{
            Command = 'Set-PurviewEndpointDlpAdvancedClassificationSetting'
            Arguments = @{ DailyBandwidthLimitInMb = 1100; BandwidthLimitEnabled = $true }
            Untargeted = 'AdvancedClassificationEnabled'; ChangedSibling = 'BandwidthLimitEnabled'; Cap = 'DailyBandwidthLimitInMB'
        }
        @{
            Command = 'Set-PurviewEndpointDlpAlwaysOnDiagnosticsSetting'
            Arguments = @{ MaximumStoragePerDeviceInMb = 1100; RetentionDays = 60 }
            Untargeted = 'TraceEventMonitoringEnabled'; ChangedSibling = 'TraceFileRetentionInDays'; Cap = 'TraceFolderSizeLimitInMB'
        }
    ) {
        $originalSibling = '{"Setting":"' + $Untargeted + '","Value":"TRUE","Extra":"from preflight"}'
        $snapshots = @(
            $originalSibling
            (@{ Setting = $ChangedSibling; Value = 'false' } | ConvertTo-Json -Compress)
            (@{ Setting = $Cap; Value = '1000' } | ConvertTo-Json -Compress)
        )
        $writes = [System.Collections.Generic.List[hashtable]]::new()
        $reads = [System.Collections.Generic.List[int]]::new()
        Mock Get-PurviewPageHeader { @{} } -ModuleName PurviewInternals -ParameterFilter { $Page -eq 'EndpointDlp' }
        Mock Start-Sleep {} -ModuleName PurviewInternals
        Mock Invoke-WebRequest { throw 'Unexpected HTTP request.' } -ModuleName PurviewInternals
        Mock Invoke-PurviewAdminApiCommand { $writes.Add($Parameters) } -ModuleName PurviewInternals
        Mock Invoke-PurviewRegisteredRoute {
            $reads.Add($writes.Count)
            $rows = if ($writes.Count) { $writes[0].EndpointDlpGlobalSettingsPsws } else { $snapshots }
            if ($reads.Count -eq 2) {
                $rows = @($rows | Where-Object { $_ -notlike "*$Untargeted*" })
            }
            [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = @($rows) }) }
        } -ModuleName PurviewInternals -ParameterFilter { $Name -eq 'GetDlpSetting' }

        & $Command @Arguments -Confirm:$false
        $writes | Should -HaveCount 1
        @($reads) | Should -Be @(0, 1, 1)
        $writes[0].EndpointDlpGlobalSettingsPsws[0] | Should -BeExactly $originalSibling
        Should -Invoke Start-Sleep -ModuleName PurviewInternals -Times 1 -Exactly
    }
}
