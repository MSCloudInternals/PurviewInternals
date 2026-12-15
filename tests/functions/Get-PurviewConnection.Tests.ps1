Describe 'Get-PurviewConnection safe status' {
    It 'returns detached metadata without changing the active route or validation history' {
        InModuleScope PurviewInternals {
            $previousConnection = $script:purviewPortalConnection
            try {
                $script:purviewPortalConnection = [pscustomobject]@{
                    PSTypeName = 'PurviewPortal.Connection'
                    TenantId = 'fixture-active-tenant'
                    Validation = @([pscustomobject]@{ Name = 'fixture-check'; StatusCode = 200 })
                }
                $public = Get-PurviewConnection
                $public.PSObject.TypeNames[0] | Should -BeExactly 'PurviewPortal.Connection'
                $public.TenantId = 'fixture-caller-edit'
                $public.Validation[0].StatusCode = 404
                $current = Get-PurviewConnection
                $current.TenantId | Should -BeExactly 'fixture-active-tenant'
                $current.Validation[0].StatusCode | Should -Be 200
            }
            finally {
                $script:purviewPortalConnection = $previousConnection
            }
        }
    }

    It 'reports only fixed fields for <Mode>' -ForEach @(
        @{ Mode = 'disconnected'; Connected = $false }
        @{ Mode = 'session without published connection'; SessionOnly = $true; Connected = $false }
        @{ Mode = 'connected without a retained profile'; Connected = $true }
        @{ Mode = 'connected with its retained profile'; Connected = $true; Retained = $true }
        @{ Mode = 'candidate session with a stale profile binding'; Connected = $true; Stale = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Connected = $Connected; SessionOnly = $SessionOnly; Retained = $Retained; Stale = $Stale } {
            param($Connected, $SessionOnly, $Retained, $Stale)
            $null = Disconnect-PurviewPortal
            try {
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $connection = [pscustomobject]@{
                    Username = 'synthetic-account@example.test'
                    TenantId = 'synthetic-tenant-id'
                    BrowserPath = 'synthetic-browser-path'
                    BrowserProfilePath = 'synthetic-profile-path'
                    HasRetainedBrowserProfile = $true
                    Validated = $true
                    WebSession = $session
                    AuthData = 'synthetic-auth-canary'
                }
                if ($Connected -or $SessionOnly) { $script:purviewPortalSession = $session }
                if ($Connected) { $script:purviewPortalConnection = $connection }
                if ($Retained -or $Stale) {
                    $bindingSession = if ($Stale) { [Microsoft.PowerShell.Commands.WebRequestSession]::new() } else { $session }
                    $script:purviewRetainedBrowserProfile = @{ Connection = $connection; WebSession = $bindingSession }
                }
                Mock Invoke-WebRequest { throw 'Unexpected network request.' }
                Mock Invoke-PurviewPortalRequest { throw 'Unexpected portal request.' }
                Mock Test-Path { throw 'Unexpected filesystem check.' }

                $status = Get-PurviewConnection -Status
                ($status.PSObject.Properties.Name -join ',') |
                    Should -Be 'Connected,HasRetainedBrowserProfile,AccountVerification,ResourceTenantVerification'
                $status.Connected | Should -Be $Connected
                $status.HasRetainedBrowserProfile | Should -Be ([bool]$Retained)
                $status.AccountVerification | Should -Be 'Unknown'
                $status.ResourceTenantVerification | Should -Be 'Unknown'
                ($status | ConvertTo-Json -Compress) | Should -Not -Match 'synthetic-|WebSession|AuthData|Username|TenantId|Validated'

                if ($Connected) { [object]::ReferenceEquals((Get-PurviewConnection), $connection) | Should -BeFalse }
                else { Get-PurviewConnection | Should -BeNullOrEmpty }
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Invoke-PurviewPortalRequest -Times 0 -Exactly
                Should -Invoke Test-Path -Times 0 -Exactly
            }
            finally { $null = Disconnect-PurviewPortal }
        }
    }
}

Describe 'Get-PurviewConnection identity verification' {
    It 'reports independent verdicts for <Scenario> and scopes them to the active connection' -ForEach @(
        @{ Scenario = 'matching evidence'; AccountVerdict = 'Verified'; TenantVerdict = 'Verified' }
        @{ Scenario = 'a different principal'; OtherAccount = $true; AccountVerdict = 'Mismatch'; TenantVerdict = 'Verified' }
        @{ Scenario = 'a different organization'; OtherTenant = $true; AccountVerdict = 'Verified'; TenantVerdict = 'Mismatch' }
        @{ Scenario = 'missing Graph organization access'; OrganizationUnavailable = $true; AccountVerdict = 'Verified'; TenantVerdict = 'Unknown' }
        @{ Scenario = 'a missing portal principal'; MissingPortalPrincipal = $true; AccountVerdict = 'Unknown'; TenantVerdict = 'Verified' }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            OtherAccount = $OtherAccount; OtherTenant = $OtherTenant; OrganizationUnavailable = $OrganizationUnavailable
            MissingPortalPrincipal = $MissingPortalPrincipal; AccountVerdict = $AccountVerdict; TenantVerdict = $TenantVerdict
        } {
            param($OtherAccount, $OtherTenant, $OrganizationUnavailable, $MissingPortalPrincipal, $AccountVerdict, $TenantVerdict)
            $null = Disconnect-PurviewPortal
            try {
                $tenant = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
                $principal = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
                $script:fixturePortalPrincipal = if (-not $MissingPortalPrincipal) { $principal }
                $script:fixtureGraphPrincipal = if ($OtherAccount) { [guid]::NewGuid().ToString() } else { $principal }
                $script:fixtureGraphTenant = if ($OtherTenant) { [guid]::NewGuid().ToString() } else { $tenant }
                $script:fixtureOrganizationUnavailable = $OrganizationUnavailable
                $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $session.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-auth', '/', 'purview.microsoft.com'))
                $session.Cookies.Add([Net.Cookie]::new('XSRF-TOKEN', 'synthetic-xsrf', '/', 'purview.microsoft.com'))
                $null = Connect-PurviewPortal -WebSession $session -TenantId $tenant -SkipValidation
                $connection = $script:purviewPortalConnection

                Mock Invoke-PurviewProxyRequest -ParameterFilter { $Path -eq '/cpm/v1.0/ApplicationUserContext' } {
                    [pscustomobject]@{ userInfo = [pscustomobject]@{ id = $script:fixturePortalPrincipal } }
                }
                Mock Invoke-PurviewPortalRequest -ParameterFilter { $Path -like '/api/Auth/getToken?resource=*' } {
                    [pscustomobject]@{ Token = 'synthetic-graph-token' }
                }
                Mock Invoke-RestMethod -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/me?$select=id' } {
                    [pscustomobject]@{ id = $script:fixtureGraphPrincipal }
                }
                Mock Invoke-RestMethod -ParameterFilter { $Uri -eq 'https://graph.microsoft.com/v1.0/organization?$select=id' } {
                    if ($script:fixtureOrganizationUnavailable) { throw 'Synthetic Graph error.' }
                    [pscustomobject]@{ value = @([pscustomobject]@{ id = $script:fixtureGraphTenant }) }
                }

                $verified = Get-PurviewConnection -VerifyIdentity
                $verified.AccountVerification | Should -BeExactly $AccountVerdict
                $verified.ResourceTenantVerification | Should -BeExactly $TenantVerdict
                ($verified | ConvertTo-Json) | Should -Not -Match 'synthetic-|aaaaaaaa-|bbbbbbbb-'
                $status = Get-PurviewConnection -Status
                $status.AccountVerification | Should -BeExactly $AccountVerdict
                $status.ResourceTenantVerification | Should -BeExactly $TenantVerdict
                Should -Invoke Invoke-PurviewPortalRequest -Times 1 -Exactly -ParameterFilter {
                    $SkipConnectionRefresh -and [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)
                }
                Should -Invoke Invoke-PurviewProxyRequest -Times 1 -Exactly -ParameterFilter {
                    $SkipConnectionRefresh -and [object]::ReferenceEquals($WebSession, $script:purviewPortalSession)
                }
                Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                    $Uri -like '*/organization?*' -and $Authentication -eq 'Bearer' -and $Token -is [securestring] -and $MaximumRedirection -eq 0
                }

                $session.Cookies.Add([Net.Cookie]::new('sccauth', 'synthetic-new-auth', '/', 'purview.microsoft.com'))
                (Get-PurviewConnection -Status).AccountVerification | Should -BeExactly 'Unknown'
                (Get-PurviewConnection -Status).ResourceTenantVerification | Should -BeExactly 'Unknown'
                $null = Get-PurviewConnection -VerifyIdentity

                $connection.RefreshedAt = $connection.RefreshedAt.AddSeconds(1)
                (Get-PurviewConnection -Status).AccountVerification | Should -BeExactly 'Unknown'
                (Get-PurviewConnection -Status).ResourceTenantVerification | Should -BeExactly 'Unknown'
            }
            finally { $null = Disconnect-PurviewPortal }
        }
    }
}

Describe 'Parrot operator handoff' {
    BeforeAll {
        $repository = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
        $document = Get-Content -LiteralPath (Join-Path $repository 'build/purview-browser-qualification.md') -Raw
        $handoff = [regex]::Match($document, ('(?ms)^{0}powershell\r?\n(.*?)^{0}\s*$' -f ([string][char]96 * 3))).Groups[1].Value
    }

    It 'emits only the documented outcome for <Scenario>' -ForEach @(
        @{ Scenario = 'connected'; Outcome = 'Connected' }
        @{ Scenario = 'cancelled'; ErrorId = 'PurviewBrowserSignInCancelled'; Outcome = 'Cancelled' }
        @{ Scenario = 'connected after temporary recovery'; Outcome = 'Connected'; CleanupMarker = 'PurviewTemporaryProfileRetained'; CleanupState = 'TemporaryProfileRetained'; Temporary = $true }
        @{ Scenario = 'cancelled with a retained temporary profile'; ErrorId = 'PurviewBrowserSignInCancelled'; Outcome = 'Cancelled'; CleanupMarker = 'PurviewTemporaryProfileRetained'; CleanupState = 'TemporaryProfileRetained' }
        @{ Scenario = 'prelaunch cleanup incomplete'; ErrorId = 'PurviewBrowserSignInTimedOut'; Outcome = 'TimedOut'; CleanupMarker = 'PurviewTemporaryProfileCleanupIncomplete'; CleanupState = 'TemporaryProfileCleanupIncomplete' }
        @{ Scenario = 'browser endpoint lost'; ErrorId = 'PurviewBrowserEndpointUnavailable'; Outcome = 'EndpointUnavailable' }
        @{ Scenario = 'older timeout record'; ErrorId = 'PurviewBrowserSignInTimedOut'; Outcome = 'TimedOut' }
        @{ Scenario = 'DevTools startup timeout'; ErrorId = 'PurviewBrowserSignInTimedOut'; Outcome = 'TimedOut'; Stage = 'DevToolsStartup'; ExpectStartup = $true }
        @{ Scenario = 'interrupted sign-in'; ErrorId = 'PurviewBrowserSignInCancelled'; Outcome = 'Cancelled'; Stage = 'InteractiveSignIn'; ExpectStartup = $true }
        @{ Scenario = 'invalid reported stage'; ErrorId = 'PurviewBrowserSignInFailed'; Outcome = 'Failed'; Stage = 'synthetic-invalid-stage' }
        @{ Scenario = 'unsafe profile'; ErrorId = 'PurviewBrowserDefaultProfileUnsafe'; Outcome = 'ProfileUnavailable' }
        @{ Scenario = 'unrecognized failure'; ErrorId = 'SyntheticCanaryException'; Outcome = 'Failed' }
    ) {
        $setup = {
            param($Repository, $ErrorId, $Stage, $CleanupMarker, $Temporary)
            Set-Location -LiteralPath $Repository
            $module = Import-Module ./PurviewInternals/PurviewInternals.psd1 -PassThru -ErrorAction Stop
            $global:fixtureConnects = 0
            $global:fixtureWireCalls = 0
            $global:fixtureErrorId = $ErrorId
            $global:fixtureStage = $Stage
            $global:fixtureCleanupMarker = $CleanupMarker
            $global:fixtureTemporary = $Temporary
            & $module {
                function script:Invoke-PurviewBrowserAuthentication {
                    param($Username, $TimeoutSeconds, $BrowserPath, $ProfilePath, $ResetProfile, $PrivateSession, $UserAgent)
                    $global:fixtureConnects++
                    if ($Username -or $BrowserPath -or $ProfilePath -or $ResetProfile -or $PrivateSession) {
                        throw 'Unexpected explicit selector in the handoff.'
                    }
                    Write-Warning 'Unrelated notice: synthetic-warning-canary' -WarningAction SilentlyContinue
                    if ($global:fixtureCleanupMarker) {
                        Write-Warning ('{0}: synthetic-private-warning-canary' -f $global:fixtureCleanupMarker) -WarningAction SilentlyContinue
                    }
                    if ($global:fixtureErrorId) {
                        $target = 'synthetic-sensitive-target'
                        if ($global:fixtureStage) {
                            $target = [pscustomobject]@{
                                Attempt = 2
                                Stage = $global:fixtureStage
                                ElapsedMilliseconds = 23000L
                                PrivateField = 'synthetic-sensitive-target'
                            }
                        }
                        throw [System.Management.Automation.ErrorRecord]::new(
                            [InvalidOperationException]::new('synthetic-sensitive-error-canary'),
                            $global:fixtureErrorId, 'InvalidOperation', $target
                        )
                    }
                    [pscustomobject]@{
                        BrowserPath = Join-Path ([IO.Path]::GetPathRoot($PWD.Path)) 'synthetic-browser'
                        ProfilePath = if (-not $global:fixtureTemporary) { Join-Path ([IO.Path]::GetPathRoot($PWD.Path)) 'synthetic-profile' }
                        SccAuthCookieValue = 'synthetic-auth-canary'
                        Cookies = @(
                            [pscustomobject]@{ name = 'sccauth'; value = 'synthetic-auth-canary'; domain = 'purview.microsoft.com'; path = '/' }
                            [pscustomobject]@{ name = 'XSRF-TOKEN'; value = 'synthetic-xsrf-canary'; domain = 'purview.microsoft.com'; path = '/' }
                        )
                    }
                }
                function script:Invoke-WebRequest { $global:fixtureWireCalls++; throw 'Unexpected wire call.' }
                function script:Invoke-PurviewPortalRequest { $global:fixtureWireCalls++; throw 'Unexpected validation call.' }
            }
        }

        $runner = [powershell]::Create()
        try {
            $handoff | Should -Not -BeNullOrEmpty
            $null = $runner.AddScript($setup.ToString()).AddArgument($repository).AddArgument($ErrorId).AddArgument($Stage).AddArgument($CleanupMarker).AddArgument([bool]$Temporary).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $null = $runner.AddScript($handoff)
            $output = @($runner.Invoke())
            foreach ($stream in @('Error', 'Warning', 'Debug', 'Verbose', 'Information', 'Progress')) {
                $runner.Streams.$stream.Count | Should -Be 0
            }
            $output.Count | Should -Be 1
            [string]$output[0] | Should -Not -Match 'synthetic-|WebSession|Cookie|Username|TenantId|Validated'
            $report = [string]$output[0] | ConvertFrom-Json
            $report.Phase | Should -Be 'BrowserSignIn'
            $report.Outcome | Should -Be $Outcome
            $report.Cleanup | Should -Be $(if ($CleanupState) { $CleanupState } else { 'NoneReported' })
            if ($CleanupState -eq 'TemporaryProfileRetained') {
                $report.CleanupAction | Should -Match 'Close any dedicated window'
            }
            elseif ($CleanupState) {
                $report.CleanupAction | Should -Match 'temporary-profile cleanup guidance'
            }
            else { $report.CleanupAction | Should -BeNullOrEmpty }
            if ($ExpectStartup) {
                ($report.Startup.PSObject.Properties.Name -join ',') | Should -Be 'Attempt,Stage,ElapsedMilliseconds'
                $report.Startup.Attempt | Should -Be 2
                $report.Startup.Stage | Should -Be $Stage
                $report.Startup.ElapsedMilliseconds | Should -Be 23000
            }
            else { $report.Startup | Should -BeNullOrEmpty }
            if ($ErrorId) { $report.Status | Should -BeNullOrEmpty }
            else {
                $report.Status.Connected | Should -BeTrue
                $report.Status.HasRetainedBrowserProfile | Should -Be (-not $Temporary)
                $report.Status.AccountVerification | Should -Be 'Unknown'
                $report.Status.ResourceTenantVerification | Should -Be 'Unknown'
            }
            $runner.Runspace.SessionStateProxy.GetVariable('fixtureConnects') | Should -Be 1
            $runner.Runspace.SessionStateProxy.GetVariable('fixtureWireCalls') | Should -Be 0
        }
        finally { $runner.Dispose() }
    }
}

Describe 'Purview connection command help' {
    It 'documents the browser contract on <CommandName>' -ForEach @(
        @{ CommandName = 'Connect-PurviewPortal' }
        @{ CommandName = 'Connect-PurviewPortalByBrowser' }
    ) {
        $help = Get-Help $CommandName -Full
        $description = $help.Description.Text -join ' '
        $description | Should -Match 'same browser and profile'
        $description | Should -Match 'normal browser\s+or operating system prompt'
        $description | Should -Match 'Broker SSO requires a supported Purview transport'

        $parameters = $help.Parameters.Parameter
        $privateHelp = ($parameters | Where-Object Name -eq 'PrivateSession').Description.Text -join ' '
        $privateHelp | Should -Match 'temporary browser profile'
        $privateHelp | Should -Match 'takes precedence over ProfilePath'
        ($parameters | Where-Object Name -eq 'TenantId').Description.Text -join ' ' |
            Should -Match 'tenant routing selector'
        ($parameters | Where-Object Name -eq 'SkipValidation').Description.Text -join ' ' |
            Should -Match 'Ordinary session setup can still'
        $examples = $help.Examples.Example.Code -join ' '
        $examples | Should -Match ($CommandName + ' -ProfilePath')
        $examples | Should -Match ($CommandName + ' -PrivateSession')

        $command = Get-Command $CommandName -Module PurviewInternals
        $command.Parameters.ContainsKey('SSO') | Should -Be ($CommandName -eq 'Connect-PurviewPortal')
        if ($CommandName -eq 'Connect-PurviewPortal') {
            foreach ($name in 'KeyFilePath', 'EstsAuthCookieValue', 'SecureEstsAuthCookieValue', 'Xsrf', 'Browser', 'Credential', 'Password', 'TemporaryAccessPass', 'PhoneSignIn') {
                $command.Parameters.ContainsKey($name) | Should -BeTrue
            }
        }
        else {
            foreach ($name in 'Passkey', 'KeyFilePath', 'EstsAuthCookieValue', 'SecureEstsAuthCookieValue', 'Xsrf', 'SkipTenantSelection', 'Browser') {
                $command.Parameters.ContainsKey($name) | Should -BeFalse
            }
        }
    }

    It 'keeps Browser as the default and exposes the unified authentication parameter sets' {
        $command = Get-Command Connect-PurviewPortal -Module PurviewInternals
        $command.DefaultParameterSet | Should -Be 'Browser'
        (($command.ParameterSets.Name | Sort-Object) -join ',') | Should -Be 'Browser,Credential,CredentialExplicit,EstsPlainText,EstsSecureString,Manual,PhoneSignIn,ResetWebSession,SoftwarePasskey,SSO,TemporaryAccessPass,WebSession'
        (Get-Command Set-PurviewConnectionSettings).Parameters.ContainsKey('Xsrf') | Should -BeTrue
        $manual = $command.ParameterSets | Where-Object Name -eq 'Manual'
        $webSession = $command.ParameterSets | Where-Object Name -eq 'WebSession'
        ($manual.Parameters | Where-Object Name -eq 'SccAuth').IsMandatory | Should -BeTrue
        ($webSession.Parameters | Where-Object Name -eq 'WebSession').IsMandatory | Should -BeTrue
        $manual.Parameters.Name | Should -Not -Contain 'PrivateSession'
        $webSession.Parameters.Name | Should -Not -Contain 'PrivateSession'

        $help = Get-Help Connect-PurviewPortal -Full
        ($help.Parameters.Parameter | Where-Object Name -eq 'SccAuth').Description.Text -join ' ' |
            Should -Match 'Manual parameter set'
        ($help.Parameters.Parameter | Where-Object Name -eq 'WebSession').Description.Text -join ' ' |
            Should -Match 'existing WebRequestSession'
    }
}
