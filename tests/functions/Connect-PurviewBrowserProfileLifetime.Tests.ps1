Describe 'Browser entry point in a fresh PowerShell process' {
    It 'reaches browser discovery with only PurviewInternals imported' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $fixturePath = Join-Path $TestDrive 'Test-PurviewColdStartup.ps1'
        $missingBrowser = Join-Path $TestDrive 'missing-browser'
        @'
param($Manifest, $BrowserPath, $ProfilePath)
$ErrorActionPreference = 'Stop'
Import-Module $Manifest
try {
    $null = Connect-PurviewPortal -BrowserPath $BrowserPath -ProfilePath $ProfilePath
}
catch {
    if ($_.Exception.Message -ne 'The specified browser executable was not found. Check -BrowserPath.') {
        throw
    }
    if ([IO.Directory]::Exists($ProfilePath)) {
        throw 'Browser discovery unexpectedly created the profile directory.'
    }
    'BrowserDiscoveryReached'
    exit 0
}
throw 'Connection unexpectedly succeeded.'
'@ | Set-Content -LiteralPath $fixturePath

        $powerShellPath = (Get-Process -Id $PID).Path
        $result = & $powerShellPath -NoProfile -NonInteractive -File $fixturePath $manifest $missingBrowser (Join-Path $TestDrive 'profile')
        $LASTEXITCODE | Should -Be 0
        $result | Should -Be 'BrowserDiscoveryReached'
    }
}

Describe 'Purview retained browser profile lifetime' {
    It 'publishes the correct capability after <Mode>' -ForEach @(
        @{ Mode = 'ordinary Browser'; Retained = $true; Attempts = 1 }
        @{ Mode = 'relative Browser profile'; Retained = $true; Attempts = 1; Relative = $true }
        @{ Mode = 'filesystem drive profile'; Retained = $true; Attempts = 1; FileSystemDrive = $true }
        @{ Mode = 'provider-qualified relative profile'; Retained = $true; Attempts = 1; Relative = $true; ProfilePrefix = 'FileSystem::./' }
        @{ Mode = 'module-qualified relative profile'; Retained = $true; Attempts = 1; Relative = $true; ProfilePrefix = 'Microsoft.PowerShell.Core\FileSystem::./' }
        @{ Mode = 'provider-qualified absolute profile with mixed separators'; Retained = $true; Attempts = 1; MixedAbsolute = $true; ProfilePrefix = 'FileSystem::' }
        @{ Mode = 'module-qualified absolute profile with mixed separators'; Retained = $true; Attempts = 1; MixedAbsolute = $true; ProfilePrefix = 'Microsoft.PowerShell.Core\FileSystem::' }
        @{ Mode = 'qualified relative profile from Variable drive'; Retained = $true; Attempts = 1; Relative = $true; FromVariableDrive = $true; ProfilePrefix = 'FileSystem::.\' }
        @{ Mode = 'temporary recovery'; Recovery = $true; Attempts = 2 }
        @{ Mode = 'PrivateSession'; Private = $true; Attempts = 1 }
    ) {
        $fixturePath = Join-Path TestDrive: ([guid]::NewGuid().ToString())
        $root = (New-Item -Path $fixturePath -ItemType Directory).FullName
        $profileName = if ($ProfilePrefix) { 'caller [profile]' } else { 'caller profile' }
        $profile = (New-Item -Path (Join-Path $root $profileName) -ItemType Directory).FullName
        $marker = (New-Item -Path (Join-Path $profile 'caller-marker') -ItemType File).FullName
        $profileInput = if ($FileSystemDrive) {
            Join-Path $fixturePath 'caller profile'
        }
        elseif ($MixedAbsolute) {
            $slashRoot = $root.Replace([char]'\', [char]'/')
            $qualifiedPath = "$ProfilePrefix$slashRoot\$profileName"
            (Get-Item -LiteralPath $qualifiedPath).FullName | Should -BeExactly $profile
            $qualifiedPath
        }
        elseif ($ProfilePrefix) { "$ProfilePrefix$profileName" }
        elseif ($Relative) { "./$profileName" }
        else { $profile }

        InModuleScope PurviewInternals -Parameters @{
            FixtureRoot = $root; Profile = $profile; Marker = $marker
            ProfileInput = $profileInput; Relative = [bool]$Relative; FromVariableDrive = [bool]$FromVariableDrive
            Retained = [bool]$Retained; Private = [bool]$Private
            Recovery = [bool]$Recovery; Attempts = $Attempts
        } {
            param($FixtureRoot, $Profile, $Marker, $ProfileInput, $Relative, $FromVariableDrive, $Retained, $Private, $Recovery, $Attempts)
            $null = Disconnect-PurviewPortal
            $script:fixtureTemporaryProfile = Join-Path $FixtureRoot 'temporary'
            $script:fixtureBrowser = (New-Item -Path (Join-Path $FixtureRoot 'synthetic-browser') -ItemType File).FullName
            $script:fixtureRecovery = $Recovery
            $script:fixtureLaunches = [System.Collections.Generic.List[string]]::new()

            Mock Resolve-PurviewBrowserPath { $script:fixtureBrowser }
            Mock Get-PurviewBrowserDefaultProfilePath { throw 'Unexpected default profile discovery.' }
            Mock New-PurviewBrowserTemporaryProfile {
                (New-Item -Path $script:fixtureTemporaryProfile -ItemType Directory).FullName
            }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-PurviewBrowserProcess {
                $profileArgument = $ArgumentList | Where-Object { $_ -like '--user-data-dir=*' }
                $script:fixtureLaunches.Add($profileArgument.Substring('--user-data-dir='.Length))
                [pscustomobject]@{ Id = 42 }
            }
            Mock Stop-PurviewBrowserProcess {}
            Mock Start-Sleep {}
            Mock Get-PurviewBrowserCdpVersion {
                if ($script:fixtureRecovery -and $script:fixtureLaunches.Count -eq 1) { throw 'Synthetic startup failure.' }
                @{ webSocketDebuggerUrl = 'ws://offline-fixture' }
            }
            Mock Get-PurviewBrowserPreferredTargetContext {
                @{ Type = 'page'; Url = 'https://purview.microsoft.com/'; WebSocketUrl = 'ws://offline-fixture' }
            }
            Mock Get-PurviewBrowserCookieJar {
                [pscustomobject]@{ name = 'sccauth'; value = 'synthetic'; domain = 'purview.microsoft.com'; path = '/' }
                [pscustomobject]@{ name = 'XSRF-TOKEN'; value = 'synthetic'; domain = 'purview.microsoft.com'; path = '/' }
            }
            Mock Invoke-PurviewBrowserDevToolsCommand {
                @{ result = @{ value = '{"statusCode":200,"ok":true,"body":"synthetic"}' } }
            }
            Mock Invoke-WebRequest { throw 'Unexpected wire request.' }

            if ($Relative) { Push-Location -LiteralPath $FixtureRoot }
            if ($FromVariableDrive) { Push-Location Variable: }
            try {
                $connection = Connect-PurviewPortal -ProfilePath $ProfileInput -PrivateSession:$Private -SkipValidation -ErrorAction Stop
            }
            finally {
                if ($FromVariableDrive) { Pop-Location }
                if ($Relative) { Pop-Location }
            }
            $script:fixtureLaunches.Count | Should -Be $Attempts
            $connection.HasRetainedBrowserProfile | Should -Be $Retained
            if ($Retained) { $script:fixtureLaunches[0] | Should -BeExactly $Profile }
            $connection.Source | Should -Be 'BrowserCookies'
            $script:purviewPortalSession | Should -Not -BeNullOrEmpty
            (Get-PurviewConnection).HasRetainedBrowserProfile | Should -Be $Retained
            Test-Path -LiteralPath $Marker | Should -BeTrue

            if ($Retained) {
                $connection.BrowserProfilePath | Should -Be $Profile
                $activeProfile = $script:purviewRetainedBrowserProfile
                $activeSession = $script:purviewPortalSession
                $candidate = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
                $candidate.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic candidate', '/', 'purview.microsoft.com'))
                $candidate.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic candidate', '/', 'purview.microsoft.com'))
                $script:fixtureStatusDuringValidation = $null
                $script:fixtureProfileDuringValidation = $null
                Mock Invoke-PurviewPortalRequest {
                    $script:fixtureStatusDuringValidation = Get-PurviewConnection -Status
                    $script:fixtureProfileDuringValidation = $script:purviewRetainedBrowserProfile
                    throw 'Synthetic candidate rejection.'
                }
                { Connect-PurviewPortal -WebSession $candidate -ErrorAction Stop } | Should -Throw '*CachedRoles*'
                Should -Invoke Invoke-PurviewPortalRequest -Times 1 -Exactly
                $script:fixtureStatusDuringValidation.HasRetainedBrowserProfile | Should -BeTrue
                [object]::ReferenceEquals($script:fixtureProfileDuringValidation, $activeProfile) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewRetainedBrowserProfile, $activeProfile) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalSession, $activeSession) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalConnection, $activeProfile.Connection) | Should -BeTrue
                [object]::ReferenceEquals($script:purviewPortalConnection, $connection) | Should -BeFalse
                (Get-PurviewConnection).HasRetainedBrowserProfile | Should -BeTrue

                # Public metadata is informational. It cannot redirect the retained capability.
                $connection.BrowserProfilePath = Join-Path $FixtureRoot 'unrelated'
                $connection.BrowserPath = 'unrelated'
                (Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -Headers @{} -ErrorAction Stop).StatusCode |
                    Should -Be 200
                $script:fixtureLaunches[-1] | Should -Be $Profile
                Should -Invoke Resolve-PurviewBrowserPath -Times 1 -Exactly
                Should -Invoke Start-PurviewBrowserProcess -Times 2 -Exactly -ParameterFilter { $BrowserPath -eq $script:fixtureBrowser }
                Should -Invoke Invoke-PurviewBrowserDevToolsCommand -Times 1 -Exactly -ParameterFilter {
                    $ConnectionGuard.ContainsKey('ConnectionRevision')
                }
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -BrowserPath 'unrelated' -ErrorAction Stop } |
                    Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'

                $movedBrowser = Join-Path $FixtureRoot 'synthetic-browser-moved'
                Move-Item -LiteralPath $script:fixtureBrowser -Destination $movedBrowser
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction Stop } |
                    Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'
                Should -Invoke Resolve-PurviewBrowserPath -Times 1 -Exactly

                Move-Item -LiteralPath $movedBrowser -Destination $script:fixtureBrowser
                Move-Item -LiteralPath $Profile -Destination (Join-Path $FixtureRoot 'caller-profile-moved')
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction Stop } |
                    Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'
                $script:fixtureLaunches.Count | Should -Be 2
            }
            else {
                $connection.BrowserProfilePath | Should -BeNullOrEmpty
                (Get-PurviewConnection).BrowserProfilePath | Should -BeNullOrEmpty
                $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
                $script:fixtureLaunches[-1] | Should -Be $script:fixtureTemporaryProfile
                Test-Path -LiteralPath $script:fixtureTemporaryProfile | Should -BeTrue
                { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction Stop } |
                    Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'
                $script:fixtureLaunches.Count | Should -Be $Attempts
            }

            $null = Disconnect-PurviewPortal
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
            Get-PurviewConnection | Should -BeNullOrEmpty
            { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction Stop } |
                Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'
            Should -Invoke Get-PurviewBrowserDefaultProfilePath -Times 0 -Exactly
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }
    }

    It 'clears a previous capability for a successful <Mode> reconnect' -ForEach @(
        @{ Mode = 'Manual' }
        @{ Mode = 'WebSession'; UseSession = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ UseSession = [bool]$UseSession } {
            param($UseSession)
            $null = Disconnect-PurviewPortal
            $script:purviewRetainedBrowserProfile = @{ Marker = 'prior synthetic capability' }
            $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            $session.Cookies.Add([System.Net.Cookie]::new('sccauth', 'synthetic', '/', 'purview.microsoft.com'))
            $session.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic', '/', 'purview.microsoft.com'))
            Mock Invoke-WebRequest {
                $WebSession.Cookies.Add([System.Net.Cookie]::new('XSRF-TOKEN', 'synthetic', '/', 'purview.microsoft.com'))
                @{ StatusCode = 200 }
            }
            Mock Resolve-PurviewBrowserPath { throw 'Unexpected browser resolver.' }
            Mock Start-PurviewBrowserProcess { throw 'Unexpected launch.' }

            $connection = if ($UseSession) {
                Connect-PurviewPortal -WebSession $session -SkipValidation -ErrorAction Stop
            }
            else {
                Connect-PurviewPortal -SccAuth 'synthetic manual' -SkipValidation -ErrorAction Stop
            }
            $connection.HasRetainedBrowserProfile | Should -BeFalse
            $connection.BrowserProfilePath | Should -BeNullOrEmpty
            $script:purviewRetainedBrowserProfile | Should -BeNullOrEmpty
            { Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction Stop } |
                Should -Throw -ErrorId 'PurviewBrowserProfileUnavailable*'
            Should -Invoke Resolve-PurviewBrowserPath -Times 0 -Exactly
            Should -Invoke Start-PurviewBrowserProcess -Times 0 -Exactly
            $null = Disconnect-PurviewPortal
        }
    }

    It 'terminates a caller without a retained profile under <Action>' -ForEach @(
        @{ Action = 'Ignore' }
        @{ Action = 'Stop' }
    ) {
        $exercise = {
            param($Manifest, $Action)
            $global:fixtureEffects = 0
            $global:fixtureContinued = $false
            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            & $module {
                function script:Resolve-PurviewBrowserPath { $global:fixtureEffects++; throw 'Unexpected resolver.' }
                function script:Get-PurviewBrowserDefaultProfilePath { $global:fixtureEffects++; throw 'Unexpected fallback.' }
                function script:Start-PurviewBrowserProcess { $global:fixtureEffects++; throw 'Unexpected launch.' }
                function script:Invoke-LifetimeFixtureCaller {
                    param($Action)
                    Invoke-PurviewBrowserContextRequest -Uri 'https://purview.microsoft.com/fixture' -ErrorAction $Action
                    $global:fixtureContinued = $true
                }
            }
            & $module { param($Action) Invoke-LifetimeFixtureCaller -Action $Action } $Action
        }

        $runner = [powershell]::Create()
        try {
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($exercise.ToString()).AddArgument($manifest).AddArgument($Action)
            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch { $failure = $_.Exception }
            $output | Should -BeNullOrEmpty
            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('fixtureEffects') | Should -Be 0
            $state.GetVariable('fixtureContinued') | Should -BeFalse
            $ids = @($runner.Streams.Error.FullyQualifiedErrorId)
            while ($failure) {
                if ($failure -is [System.Management.Automation.IContainsErrorRecord]) {
                    $ids += $failure.ErrorRecord.FullyQualifiedErrorId
                }
                $failure = $failure.InnerException
            }
            ($ids -join ' ') | Should -Match 'PurviewBrowserProfileUnavailable'
        }
        finally { $runner.Dispose() }
    }
}

Describe 'Explicit browser profile path validation' {
    It 'stops <EntryPoint> before launch or recovery for <InputKind> with <Action>' -ForEach @(
        @{ EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore'; InputKind = 'a variable path'; PathInput = 'Variable:purviewNonFileProfileFixture' }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Action = 'SilentlyContinue'; InputKind = 'a variable path'; PathInput = 'Variable:purviewNonFileProfileFixture' }
        @{ EntryPoint = 'Connect-PurviewPortal'; Action = 'Ignore'; InputKind = 'an unqualified path from Variable drive'; PathInput = './purviewNonFileProfileFixture'; FromVariableDrive = $true }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Action = 'SilentlyContinue'; InputKind = 'an empty filesystem qualifier'; PathInput = 'FileSystem::' }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [PowerShell]::Create()
        try {
            $null = $runner.AddScript({
                param($ModuleManifest, $EntryPoint, $Action, $PathInput, $FromVariableDrive)
                $global:purviewNonFileProfileFixture = 'synthetic variable'
                $global:purviewProfileEffects = 0
                $global:purviewProfileContinued = $false
                $module = Import-Module $ModuleManifest -PassThru -ErrorAction Stop
                & $module {
                    function script:Resolve-PurviewBrowserPath { 'synthetic-browser' }
                    function script:Start-PurviewBrowserProcess {
                        $global:purviewProfileEffects++
                        throw 'Unexpected fixture launch.'
                    }
                    function script:New-PurviewBrowserTemporaryProfile {
                        $global:purviewProfileEffects++
                        throw 'Unexpected fixture recovery.'
                    }
                    function script:Invoke-WebRequest { throw 'Unexpected fixture network request.' }
                }
                if ($FromVariableDrive) { Set-Location Variable: }
                & $EntryPoint -ProfilePath $PathInput -SkipValidation -ErrorAction $Action
                $global:purviewProfileContinued = $true
            }).AddArgument($manifest).AddArgument($EntryPoint).AddArgument($Action).AddArgument($PathInput).AddArgument([bool]$FromVariableDrive)

            $fixtureResult = @()
            $fixtureFailure = $null
            try { $fixtureResult = @($runner.Invoke()) }
            catch [System.Management.Automation.MethodInvocationException] {
                $fixtureFailure = $_.Exception.InnerException.ErrorRecord
            }
            $runner.Commands.Clear()
            $null = $runner.AddScript({
                [pscustomobject]@{
                    Effects = $global:purviewProfileEffects
                    Continued = $global:purviewProfileContinued
                    Connected = (Get-PurviewConnection -Status).Connected
                }
            })
            $receipt = @($runner.Invoke())[0]
            $receipt.Effects | Should -Be 0
            $receipt.Continued | Should -BeFalse
            $receipt.Connected | Should -BeFalse
            $fixtureResult | Should -BeNullOrEmpty
            $fixtureFailure.FullyQualifiedErrorId | Should -BeLike 'PurviewBrowserProfilePathInvalid*'
            $fixtureFailure.Exception.Message | Should -Not -Match 'purviewNonFileProfileFixture'
        }
        finally { $runner.Dispose() }
    }
}
