Describe 'Endpoint DLP path write confirmation' {
    It 'handles <Scenario> with one POST' -ForEach @(
        @{
            Scenario = 'Mac add with a partial response before full persistence'
            Command = 'Set-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/Test"}')
            FirstRead = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            Persisted = @('{"Setting":"MacPathExclusion","Value":"/opt/Test"}', '{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            Expected = @('/opt/Test', '/opt/test')
        }
        @{
            Scenario = 'Mac wildcard removal with a missing settings record before an empty list'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test/*' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test/a"}')
            FirstRead = $null
            Persisted = @()
            Expected = @()
        }
        @{
            Scenario = 'Windows add with a partial response before full persistence'
            Command = 'Set-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Windows'; Path = 'C:\New' }
            Baseline = @('{"Setting":"PathExclusion","Value":"C:\\Keep"}')
            FirstRead = @('{"Setting":"PathExclusion","Value":"C:\\New"}')
            Persisted = @('{"Setting":"PathExclusion","Value":"c:\\keep"}', '{"Setting":"PathExclusion","Value":"C:\\New"}')
            Expected = @('c:\keep', 'C:\New')
        }
        @{
            Scenario = 'Windows wildcard removal with only part of the requested removal persisted'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Windows'; Path = 'c:\test\*' }
            Baseline = @('{"Setting":"PathExclusion","Value":"C:\\Test\\a"}', '{"Setting":"PathExclusion","Value":"C:\\Test\\b"}')
            FirstRead = @('{"Setting":"PathExclusion","Value":"C:\\Test\\b"}')
            Persisted = @()
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with a stale native fallback array before an empty array'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstFallback = ConvertFrom-Json -InputObject '[{"Setting":"MacPathExclusion","Value":"/opt/test"}]' -NoEnumerate
            PersistedFallback = @()
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with malformed fallback JSON before a valid empty JSON array'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstFallback = '[broken'
            PersistedFallback = '[]'
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with a null PSWS row before an empty list'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstRead = @($null)
            Persisted = @()
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with an unrecognized PSWS row before an empty list'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstRead = @('{}')
            Persisted = @()
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with a nested fallback array before a valid empty array'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstFallback = '[[]]'
            PersistedFallback = '[]'
            Expected = @()
        }
        @{
            Scenario = 'Mac removal with a path row missing its value through timeout'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstRead = @('{"Setting":"MacPathExclusion"}')
            Timeout = $true
        }
        @{
            Scenario = 'Mac removal with a preserved blank path row'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}', '{"Setting":"MacPathExclusion","Value":""}')
            FirstRead = @('{"Setting":"MacPathExclusion","Value":""}')
            Expected = @()
            Immediate = $true
        }
        @{
            Scenario = 'Windows default paths with immediate persistence'
            Command = 'Set-PurviewEndpointDlpDefaultPathExclusionSetting'
            Arguments = @{ Platform = 'Windows'; Enabled = $true }
            Baseline = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"false"}')
            FirstRead = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"true"}')
            Immediate = $true
        }
        @{
            Scenario = 'Mac default paths with a scalar PSWS toggle before a valid list'
            Command = 'Set-PurviewEndpointDlpDefaultPathExclusionSetting'
            Arguments = @{ Platform = 'Mac'; Enabled = $false }
            Baseline = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"true"}')
            FirstRead = [pscustomobject]@{ Setting = 'MacDefaultPathExclusionsEnabled'; Value = 'false' }
            Persisted = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"false"}')
        }
        @{
            Scenario = 'Windows default paths reject a JSON string containing a Boolean array'
            Command = 'Set-PurviewEndpointDlpDefaultPathExclusionSetting'
            Arguments = @{ Platform = 'Windows'; Enabled = $true }
            Baseline = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"false"}')
            FirstRead = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"[true]"}')
            Persisted = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"true"}')
        }
        @{
            Scenario = 'Mac default paths with a missing toggle before persistence'
            Command = 'Set-PurviewEndpointDlpDefaultPathExclusionSetting'
            Arguments = @{ Platform = 'Mac'; Enabled = $false }
            Baseline = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"true"}')
            FirstRead = @('{"Setting":"DefaultPathExclusionsEnabled","Value":"false"}')
            Persisted = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"false"}')
        }
        @{
            Scenario = 'Mac default paths with a contradictory stale row before persistence'
            Command = 'Set-PurviewEndpointDlpDefaultPathExclusionSetting'
            Arguments = @{ Platform = 'Mac'; Enabled = $false }
            Baseline = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"true"}')
            FirstRead = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"false"}', '{"Setting":"MacDefaultPathExclusionsEnabled","Value":"true"}')
            Persisted = @('{"Setting":"MacDefaultPathExclusionsEnabled","Value":"false"}')
        }
        @{
            Scenario = 'Mac removal with stale reads through timeout'
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/test' }
            Baseline = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            FirstRead = @('{"Setting":"MacPathExclusion","Value":"/opt/test"}')
            Timeout = $true
        }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Command = $Command; Arguments = $Arguments; Baseline = $Baseline
            FirstRead = $FirstRead; Persisted = $Persisted; Expected = $Expected
            FirstFallback = $FirstFallback; PersistedFallback = $PersistedFallback
            Timeout = $Timeout; Immediate = $Immediate
        } {
            $previousSession = $script:purviewPortalSession
            $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            try {
                $script:pathReads = 0
                $script:pathRows = @(
                    @{ Settings = $Baseline }
                    @{ Settings = $FirstRead; Fallback = $FirstFallback }
                    @{ Settings = $Persisted; Fallback = $PersistedFallback }
                )
                $script:pathHoldFirstRead = $Timeout
                Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                Mock Get-PurviewPortalRequestHeader { @{} }
                Mock Start-Sleep {}
                Mock Invoke-PurviewRegisteredRoute {
                    $index = [Math]::Min($script:pathReads, 2)
                    if ($script:pathHoldFirstRead) {
                        $index = [Math]::Min($index, 1)
                    }
                    $read = $script:pathRows[$index]
                    $script:pathReads++
                    if ($null -eq $read.Settings -and $null -eq $read.Fallback) {
                        return [pscustomobject]@{ ResultData = @() }
                    }
                    [pscustomobject]@{
                        ResultData = @([pscustomobject]@{
                            EndpointDlpGlobalSettingsPsws = $read.Settings
                            EndpointDlpGlobalSettings = $read.Fallback
                            WhenChangedUTC = '2026-01-02T03:04:05Z'
                        })
                    }
                } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
                Mock Invoke-WebRequest {
                    [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
                } -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand' }

                if ($Timeout) {
                    { & $Command @Arguments -TenantId 'tenant-test' -Confirm:$false } |
                        Should -Throw -ErrorId 'PurviewEndpointDlpWriteUnconfirmed'
                }
                else {
                    $result = @(& $Command @Arguments -TenantId 'tenant-test' -PassThru -Confirm:$false)
                    if ($Arguments.ContainsKey('Enabled')) {
                        $result | Should -HaveCount 1
                        $result[0].Enabled | Should -Be $Arguments.Enabled
                    }
                    else {
                        $result | Should -HaveCount $Expected.Count
                        for ($index = 0; $index -lt $Expected.Count; $index++) {
                            $result[$index].Path | Should -BeExactly $Expected[$index]
                        }
                    }
                }

                $attempts = if ($Timeout) { 5 } elseif ($Immediate) { 1 } else { 2 }
                Should -Invoke Invoke-PurviewRegisteredRoute -Times ($attempts + 1) -Exactly
                Should -Invoke Start-Sleep -Times ($attempts - 1) -Exactly
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
                    $Method -eq 'Post' -and
                    $Headers['Origin'] -ceq 'https://purview.microsoft.com' -and
                    ($Body | ConvertFrom-Json).CmdletInput.CmdletName -eq 'Set-PolicyConfig'
                }
            }
            finally {
                $script:purviewPortalSession.Dispose()
                $script:purviewPortalSession = $previousSession
            }
        }
    }
}
