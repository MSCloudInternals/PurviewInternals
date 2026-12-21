Describe 'Endpoint DLP removal HTTP payload round-trip' {
    Context '<Command>' -ForEach @(
        @{
            Command = 'Remove-PurviewEndpointDlpPathExclusion'
            Arguments = @{ Platform = 'Mac'; Path = '/opt/demo' }
            Target = '{"Setting":"MacPathExclusion","Value":"/opt/demo"}'
        }
        @{
            Command = 'Remove-PurviewEndpointDlpUnallowedBrowser'
            Arguments = @{ Name = 'Demo'; Executable = 'demo.exe' }
            Target = '{"Setting":"UnallowedBrowser","Value":"Demo","Executable":"demo.exe"}'
        }
        @{
            Command = 'Remove-PurviewEndpointDlpUnallowedApplication'
            Arguments = @{ Name = 'Demo'; Executable = 'demo.exe' }
            Target = '{"Setting":"UnallowedApp","Value":"Demo","Executable":"demo.exe"}'
        }
    ) {
        It '<Scenario>' -ForEach @(
            @{ Scenario = 'writes an explicit empty list when only placeholders remain'; KeepSibling = $false }
            @{ Scenario = 'preserves placeholders alongside unrelated settings'; KeepSibling = $true }
        ) {
            InModuleScope PurviewInternals -Parameters @{
                Command = $Command; Arguments = $Arguments; Target = $Target; KeepSibling = $KeepSibling
            } {
                $previousSession = $script:purviewPortalSession
                $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                try {
                    $script:removalWireBody = $null
                    $script:removalBaseline = @('{}', $Target)
                    $sibling = '{"Setting":"AuditFileActivity","Value":"true","Extra":"preserve"}'
                    if ($KeepSibling) {
                        $script:removalBaseline += $sibling
                    }

                    Mock Get-PurviewPageHeader { @{} } -ParameterFilter { $Page -eq 'EndpointDlp' }
                    Mock Get-PurviewPortalRequestHeader { @{} }
                    Mock Start-Sleep {}
                    Mock Invoke-PurviewRegisteredRoute {
                        $rows = $script:removalBaseline
                        if ($null -ne $script:removalWireBody) {
                            $rows = $script:removalWireBody.CmdletInput.Parameters.EndpointDlpGlobalSettingsPsws
                        }
                        [pscustomobject]@{ ResultData = @([pscustomobject]@{ EndpointDlpGlobalSettingsPsws = $rows }) }
                    } -ParameterFilter { $Name -eq 'GetDlpSetting' -and $TenantId -eq 'tenant-test' }
                    Mock Invoke-WebRequest {
                        $script:removalWireBody = ConvertFrom-Json -InputObject $Body
                        [pscustomobject]@{ StatusCode = 200; Headers = @{ 'Content-Type' = 'application/json' }; Content = '{"value":[]}' }
                    } -ParameterFilter { $Method -eq 'Post' -and $Uri -like '*/admin/Beta/tenant-test/InvokeCommand' }

                    $failure = $null
                    try {
                        $result = @(& $Command @Arguments -TenantId 'tenant-test' -PassThru -Confirm:$false)
                    }
                    catch {
                        $failure = $_
                    }

                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly
                    $script:removalWireBody.CmdletInput.CmdletName | Should -BeExactly 'Set-PolicyConfig'
                    $rows = $script:removalWireBody.CmdletInput.Parameters.EndpointDlpGlobalSettingsPsws
                    $rows -is [array] | Should -BeTrue
                    if ($KeepSibling) {
                        $rows | Should -HaveCount 2
                        $rows[0] | Should -BeExactly '{}'
                        ($rows[1] | ConvertFrom-Json).Extra | Should -BeExactly 'preserve'
                    }
                    else {
                        $rows | Should -HaveCount 0 -Because "the serialized write must be confirmable by readback (failure: $failure)"
                    }
                    $failure | Should -BeNullOrEmpty
                    @($result | Where-Object { $_.Name -or $_.Path }) | Should -HaveCount 0
                    Should -Invoke Invoke-PurviewRegisteredRoute -Times 2 -Exactly
                    Should -Invoke Start-Sleep -Times 0 -Exactly
                }
                finally {
                    $script:purviewPortalSession.Dispose()
                    $script:purviewPortalSession = $previousSession
                }
            }
        }
    }
}
