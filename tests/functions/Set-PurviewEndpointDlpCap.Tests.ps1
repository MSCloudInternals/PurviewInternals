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
            @{ Scenario = 'an identical numeric cap'; Baseline = '01100'; Writes = 0; Reads = 1 }
            @{ Scenario = 'WhatIf'; WhatIf = $true; PassThru = $true; Writes = 0; Reads = 2 }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Command = $Command; Parameter = $Parameter; Row = $Row; Referer = $Referer
                MatchAt = $MatchAt; PassThru = $PassThru; Baseline = $Baseline; WhatIf = $WhatIf
                Writes = $Writes; Reads = $Reads; Duplicate = $Duplicate; SavedValue = $SavedValue
            } {
                $script:capWrite = $null
                $script:capReadbacks = 0
                $script:capMatchAt = $MatchAt
                $script:capSavedValue = if ($SavedValue) { $SavedValue } else { '1100' }
                $script:capDuplicate = $Duplicate
                $script:capRow = $Row
                $script:capBaseline = if ($Baseline) { $Baseline } else { '1000' }
                $script:capSiblings = @(
                    '{"Setting":"BandwidthLimitEnabled","Value":"FALSE","Extra":"preserve"}'
                    '{"Setting":"AdvancedClassificationEnabled","Value":"TRUE"}'
                    '{"Setting":"TraceEventMonitoringEnabled","Value":"FALSE"}'
                    '{"Setting":"TraceFileRetentionInDays","Value":"090"}'
                    '{"Setting":"AuditFileActivity","Value":"true"}'
                    '{}'
                )
                Mock Get-PurviewEndpointDlpPageHeader { @{} }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    if ($null -ne $script:capWrite) {
                        $script:capReadbacks++
                    }
                    $value = if ($script:capReadbacks -ge $script:capMatchAt -and $script:capWrite) { $script:capSavedValue } else { $script:capBaseline }
                    $row = '{"Setting":"' + $script:capRow + '","Value":"' + $value + '","Extra":"cap metadata"}'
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
}
