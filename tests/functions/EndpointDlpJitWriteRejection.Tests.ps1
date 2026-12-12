Describe 'Endpoint DLP JIT write rejection' {
    It 'reports an explicit rejection from <AdminCommand> before readback' -ForEach @(
        @{ Command = 'Set-PurviewEndpointDlpJustInTimeProtectionSetting'; CommandArguments = @{ Enabled = $true }; InitialEnabled = $false; AdminCommand = 'New-JitConfiguration' }
        @{ Command = 'Set-PurviewEndpointDlpJustInTimeProtectionSetting'; CommandArguments = @{ Enabled = $false }; InitialEnabled = $true; AdminCommand = 'Set-JitConfiguration' }
        @{ Command = 'Remove-PurviewEndpointDlpJustInTimeProtectionSetting'; CommandArguments = @{}; InitialEnabled = $true; AdminCommand = 'Remove-JitConfiguration' }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Command = $Command; Parameters = $CommandArguments; InitialEnabled = $InitialEnabled; AdminCommand = $AdminCommand
        } {
            param($Command, $Parameters, $InitialEnabled, $AdminCommand)
            $previousSession = $script:purviewPortalSession
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $script:purviewPortalSession = $session
            Mock Get-PurviewPortalRequestHeader { @{} }
            Mock Get-PurviewEndpointDlpJustInTimeProtectionSetting {
                [pscustomobject]@{
                    Enabled = $InitialEnabled
                    Status = if ($InitialEnabled) { 'Enabled' } else { 'NotConfigured' }
                    Identity = 'fixture-jit'
                }
            }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    StatusCode = 200
                    Headers = @{ 'Content-Type' = 'application/json' }
                    Content = '{"error":{"code":"InvalidArgument","message":"synthetic-private-rejection"},"value":[]}'
                }
            }

            try {
                $failure = {
                    & $Command @Parameters -TenantId 'fixture-tenant' -PassThru -Confirm:$false -ErrorAction SilentlyContinue
                } | Should -Throw -ErrorId 'PurviewAdminCommandRejected' -PassThru

                $failure.Exception.Message | Should -BeExactly "Purview reported that $AdminCommand failed."
                $failure.TargetObject | Should -BeNullOrEmpty
                Should -Invoke Get-PurviewEndpointDlpJustInTimeProtectionSetting -Exactly -Times 1
                Should -Invoke Invoke-WebRequest -Exactly -Times 1 -ParameterFilter {
                    (ConvertFrom-Json -InputObject $Body).CmdletInput.CmdletName -ceq $AdminCommand
                }
            }
            finally {
                $script:purviewPortalSession = $previousSession
                $session.Dispose()
            }
        }
    }
}
