Describe 'Update-PurviewConnectionSettings' {
    It 'refreshes client package version from the Purview home page content' {
        InModuleScope PurviewInternals {
            $script:purviewPortalSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
            $script:purviewPortalSession.Cookies.Add((New-Object System.Net.Cookie('sccauth', 'cookie-value', '/', 'purview.microsoft.com')))
            $script:purviewPortalConnection = [pscustomobject]@{
                TenantId             = '11111111-1111-1111-1111-111111111111'
                Username             = 'user@contoso.com'
                ClientVersion        = '1.0.1000.0'
                ClientPackageVersion = '1.1.100.0'
                RefreshedAt          = Get-Date
                SupportsProxyTenantInjection = $true
            }
            $script:purviewPortalHeaders = @{}

            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = @'
<html>
<script src="/scc-runtime/1.1.999.1/runtime.js"></script>
<script>window.__boot = {"client-version":"1.0.9999.1"};</script>
</html>
'@
                }
            } -ParameterFilter { $Uri -eq 'https://purview.microsoft.com/' }

            $result = Update-PurviewConnectionSettings

            $result.ClientVersion | Should -Be '1.0.9999.1'
            $result.ClientPackageVersion | Should -Be '1.1.999.1'
            $script:purviewPortalHeaders['client-version'] | Should -Be '1.0.9999.1'
        }
    }
}

Describe 'Purview refresh diagnostics' {
    It 'keeps refresh transport details out of emitted diagnostics with debug <DebugEnabled>' -TestCases @(
        @{ DebugEnabled = $false }
        @{ DebugEnabled = $true }
    ) {
        param($DebugEnabled)

        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest, $EnableDebug)

                $module = Import-Module $ModuleManifest -PassThru
                & $module {
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:purviewPortalSession.Headers['Authorization'] = 'synthetic-refresh-auth-canary'
                    function script:Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'synthetic-cookie' } }
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers)

                        Write-Debug $WebSession.Headers['Authorization']
                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            throw [TimeoutException]::new('synthetic-refresh-home-canary')
                        }
                        throw 'Unexpected fixture request.'
                    }
                }
                try { Update-PurviewConnectionSettings -Debug:$EnableDebug }
                catch { $_ }
            }).AddArgument($manifest).AddArgument($DebugEnabled)

            $record = @($runner.Invoke())
            $record | Should -HaveCount 1
            $record[0].FullyQualifiedErrorId | Should -BeLike 'PurviewConnectionRefreshFailed*'
            $record[0].Exception.Message | Should -Match 'Reconnect with Connect-PurviewPortal'
            ($record[0].Exception.Message + ($runner.Streams.Debug.Message -join ' ')) | Should -Not -Match 'synthetic-refresh-'
        }
        finally {
            $runner.Dispose()
        }
    }

    It 'reports a fixed verbose message when optional metadata fails and still refreshes the connection' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest)

                $module = Import-Module $ModuleManifest -PassThru
                & $module {
                    $script:purviewPortalSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                    $script:purviewPortalHeaders = @{}
                    $script:metadataRequestCount = 0
                    function script:Find-PurviewSessionCookie { [pscustomobject]@{ Value = 'synthetic-cookie' } }
                    function script:Invoke-WebRequest {
                        [CmdletBinding()]
                        param($Uri, $Method, $WebSession, $Headers)

                        if ($Uri -eq 'https://purview.microsoft.com/') {
                            return [pscustomobject]@{ Content = '{"client-version":"1.0.9988.1"}' }
                        }
                        if ($Uri -like 'https://purview.microsoft.com/api/Auth/getToken?*') {
                            $script:metadataRequestCount++
                            Write-Debug 'synthetic-refresh-broker-debug-canary'
                            Write-Verbose 'synthetic-refresh-broker-verbose-canary'
                            throw [TimeoutException]::new('synthetic-refresh-broker-error-canary')
                        }
                        throw 'Unexpected fixture request.'
                    }
                }
                Update-PurviewConnectionSettings -Debug -Verbose
                & $module { $script:metadataRequestCount }
            }).AddArgument($manifest)

            $result = @($runner.Invoke())
            $result | Should -HaveCount 2
            $result[0].ClientVersion | Should -BeExactly '1.0.9988.1'
            $result[1] | Should -Be 1
            $runner.Streams.Error | Should -HaveCount 0
            $verbose = $runner.Streams.Verbose.Message -join ' '
            $verbose | Should -Match 'The optional Purview connection metadata refresh failed'
            ($verbose + ($runner.Streams.Debug.Message -join ' ')) | Should -Not -Match 'synthetic-refresh-'
        }
        finally {
            $runner.Dispose()
        }
    }
}
