Describe 'Browser executable and dedicated profile defaults' {
    It 'accepts only a root-controlled system launcher for <Case>' -Skip:(-not $IsLinux) -ForEach @(
        @{ Case = 'a regular executable'; Direct = $true; Allowed = $true }
        @{ Case = 'a packaged symlink'; Allowed = $true }
        @{ Case = 'a group-writable target directory'; UnsafeMode = 0x41fd }
        @{ Case = 'a foreign target owner'; TargetOwner = 1234 }
        @{ Case = 'a writable executable'; TargetMode = 0x81ff }
        @{ Case = 'an executable with no execute bit'; TargetMode = 0x81a4 }
        @{ Case = 'a foreign intermediate symlink'; ForeignLink = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Direct = $Direct; Allowed = $Allowed; UnsafeMode = $UnsafeMode
            TargetOwner = $TargetOwner; TargetMode = $TargetMode; ForeignLink = $ForeignLink
        } {
            param($Direct, $Allowed, $UnsafeMode, $TargetOwner, $TargetMode, $ForeignLink)
            $script:fixtureMetadata = @{
                '/' = @{ Owner = 0; Mode = 0x41ed }
                '/usr' = @{ Owner = 0; Mode = 0x41ed }
                '/usr/bin' = @{ Owner = 0; Mode = 0x41ed }
                '/opt' = @{ Owner = 0; Mode = 0x41ed }
                '/opt/fixture' = if ($ForeignLink) { @{ Owner = 1234; Mode = 0xa1ff } } else { @{ Owner = 0; Mode = ($UnsafeMode ?? 0x41ed) } }
                '/opt/fixture/launcher' = @{ Owner = ($TargetOwner ?? 0); Mode = ($TargetMode ?? 0x81ed) }
            }
            $script:fixtureMetadata['/usr/bin/chromium-browser'] = if ($Direct) {
                @{ Owner = 0; Mode = 0x81ed }
            }
            else {
                @{ Owner = 0; Mode = 0xa1ff }
            }
            Mock Find-PurviewLinuxSystemUtility { "/offline-fixture/$Name" }
            Mock Get-PurviewLinuxPathMetadata { $script:fixtureMetadata[$Path] }
            Mock Get-PurviewLinuxSymlinkTarget { '../../opt/fixture/launcher' }
            Mock Test-Path { $LiteralPath -eq '/usr/bin/chromium-browser' }
            Mock Get-Command { throw 'Unexpected search of the user PATH.' }

            if ($Allowed) {
                Resolve-PurviewBrowserPath | Should -Be '/usr/bin/chromium-browser'
            }
            else {
                { Resolve-PurviewBrowserPath } | Should -Throw '*-BrowserPath*'
            }
            Should -Invoke Get-Command -Times 0 -Exactly
            Should -Invoke Test-Path -Times 0 -Exactly -ParameterFilter {
                -not [System.IO.Path]::IsPathFullyQualified($LiteralPath)
            }
        }
    }

    It 'never probes a relative or project browser candidate during automatic discovery' -Skip:(-not $IsLinux) {
        InModuleScope PurviewInternals {
            Mock Find-PurviewLinuxSystemUtility { "/offline-fixture/$Name" }
            Mock Test-Path { $false }
            Mock Get-Command { [pscustomobject]@{ Source = './chromium' } }

            { Resolve-PurviewBrowserPath } | Should -Throw '*-BrowserPath*'
            Should -Invoke Get-Command -Times 0 -Exactly
            Should -Invoke Test-Path -Times 0 -Exactly -ParameterFilter {
                $LiteralPath -notmatch '^/(usr/bin|bin|usr/local/bin|snap/bin)/'
            }
        }
    }

    It 'preserves Windows installation fallback and the LOCALAPPDATA profile' {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $root = (Get-Item -LiteralPath TestDrive:/).FullName
        $exercise = {
            param($Manifest, $LocalAppData)
            $originalLocalAppData = $env:LOCALAPPDATA
            try {
                Set-Variable -Name IsLinux -Scope Global -Value $false -Force
                $env:LOCALAPPDATA = $LocalAppData
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    $script:syntheticInstalledBrowser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
                    function script:Get-Command {
                        [CmdletBinding()]
                        param($Name, $CommandType)
                        if ($Name -notmatch '^[A-Za-z]:\\' -and $Name -notlike '*.exe') {
                            throw 'Used a non-Windows name in the Windows fixture.'
                        }
                    }
                    function script:Test-Path {
                        param($LiteralPath, $PathType)
                        $LiteralPath -eq $script:syntheticInstalledBrowser -and $PathType -eq 'Leaf'
                    }
                    function script:Resolve-Path {
                        param($LiteralPath)
                        [pscustomobject]@{ ProviderPath = $LiteralPath }
                    }

                    [pscustomobject]@{
                        Browser = Resolve-PurviewBrowserPath
                        Profile = Get-PurviewBrowserDefaultProfilePath
                    }
                }
            }
            finally {
                $env:LOCALAPPDATA = $originalLocalAppData
            }
        }

        $runner = [powershell]::Create()
        try {
            $null = $runner.AddScript($exercise.ToString()).AddArgument($manifest).AddArgument($root)
            $result = $runner.Invoke()
            $runner.HadErrors | Should -BeFalse
            $result.Browser | Should -Be 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
            $result.Profile | Should -Be (Join-Path $root 'PurviewInternals/BrowserProfile')
            Test-Path (Join-Path $root 'PurviewInternals') | Should -BeFalse
        }
        finally { $runner.Dispose() }
    }

    It 'honors a literal browser executable override before PATH discovery' {
        $path = (New-Item -Path TestDrive:/synthetic-executable -ItemType File).FullName
        InModuleScope PurviewInternals -Parameters @{ Browser = $path } {
            param($Browser)
            Mock Get-Command { throw 'Unexpected PATH discovery.' }
            Resolve-PurviewBrowserPath -BrowserPath $Browser | Should -Be $Browser
            Should -Invoke Get-Command -Times 0 -Exactly
        }
    }

    It 'accepts an explicit application command name' {
        InModuleScope PurviewInternals {
            Mock Test-Path { $false }
            Mock Get-Command { [pscustomobject]@{ Source = '/offline-fixture/selected-browser' } } -ParameterFilter {
                $Name -eq 'selected-browser' -and $CommandType -eq 'Application'
            }
            Resolve-PurviewBrowserPath -BrowserPath 'selected-browser' | Should -Be '/offline-fixture/selected-browser'
            Should -Invoke Get-Command -Times 1 -Exactly
        }
    }

    It 'does not expand an invalid explicit selector into a different executable' {
        InModuleScope PurviewInternals {
            Mock Test-Path { $false }
            Mock Get-Command { [pscustomobject]@{ Source = '/offline-fixture/different-browser' } }
            { Resolve-PurviewBrowserPath -BrowserPath 'different-*' } | Should -Throw '*specified browser executable was not found*'
            Should -Invoke Get-Command -Times 0 -Exactly
        }
    }

    It 'reads synthetic link metadata and its relative target without following it' -Skip:(-not $IsLinux) {
        $directory = (New-Item -Path (Join-Path TestDrive: ('link-' + [guid]::NewGuid().ToString())) -ItemType Directory).FullName
        $path = Join-Path $directory 'synthetic-link'
        $null = & /usr/bin/ln -s -- 'nested/fixture launcher' $path
        InModuleScope PurviewInternals -Parameters @{ FixtureLink = $path } {
            param($FixtureLink)
            $metadata = Get-PurviewLinuxPathMetadata -Path $FixtureLink -StatPath (Find-PurviewLinuxSystemUtility stat)
            ($metadata.Mode -band 0xf000) | Should -Be 0xa000
            Get-PurviewLinuxSymlinkTarget -Path $FixtureLink -ReadlinkPath (Find-PurviewLinuxSystemUtility readlink) |
                Should -Be 'nested/fixture launcher'
        }
    }

    It 'rejects a Linux default profile redirected at <Component>' -Skip:(-not $IsLinux) -ForEach @(
        @{ Component = '.config'; Link = $true }
        @{ Component = '.config/PurviewInternals'; Link = $true }
        @{ Component = '.config/PurviewInternals/BrowserProfile'; Link = $true }
        @{ Component = '.config/PurviewInternals/BrowserProfile/Default'; Link = $true }
        @{ Component = '.config/PurviewInternals/BrowserProfile'; Dangling = $true; Link = $true }
        @{ Component = '.config/PurviewInternals/BrowserProfile'; Link = $false }
    ) {
        $root = (New-Item -Path (Join-Path TestDrive: ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        & /usr/bin/chmod 700 -- $root
        $redirected = Join-Path $root $Component
        $destination = Join-Path $root 'unrelated directory'
        $null = New-Item -Path (Split-Path -Parent $redirected) -ItemType Directory -Force
        $parent = Split-Path -Parent $redirected
        while ($parent -ne $root) {
            & /usr/bin/chmod 700 -- $parent
            $parent = Split-Path -Parent $parent
        }
        if ($Link) {
            $null = New-Item -Path $destination -ItemType Directory
            $null = New-Item -Path $redirected -ItemType SymbolicLink -Target $destination
            if ($Dangling) { Remove-Item -LiteralPath $destination }
        }
        else {
            $null = New-Item -Path $redirected -ItemType File
        }

        InModuleScope PurviewInternals -Parameters @{ FixtureHome = $root } {
            param($FixtureHome)
            $previousHome = $HOME
            try {
                Set-Variable -Name HOME -Scope Global -Value $FixtureHome -Force
                Mock Resolve-PurviewBrowserPath { '/offline-fixture/chromium' }
                Mock Start-PurviewBrowserProcess { throw 'Unexpected browser launch.' }
                Mock New-PurviewBrowserTemporaryProfile { throw 'Unexpected recovery.' }

                { Invoke-PurviewBrowserAuthentication -ErrorAction Stop } | Should -Throw '*directories without symbolic links*'
                Should -Invoke Start-PurviewBrowserProcess -Times 0 -Exactly
                Should -Invoke New-PurviewBrowserTemporaryProfile -Times 0 -Exactly
            }
            finally { Set-Variable -Name HOME -Scope Global -Value $previousHome -Force }
        }
    }

    It 'rejects <Case> without guessing profile ownership' -Skip:(-not $IsLinux) -ForEach @(
        @{ Case = 'an existing mode-0755 profile'; Mode = 493; Component = 'BrowserProfile' }
        @{ Case = 'an existing mode-0777 profile'; Mode = 511; Component = 'BrowserProfile' }
        @{ Case = 'an existing foreign-owned profile'; Mode = 448; Component = 'BrowserProfile'; Foreign = $true }
        @{ Case = 'unverifiable ownership metadata'; Mode = 448; Component = 'BrowserProfile'; Unverifiable = $true }
        @{ Case = 'an other-writable module directory'; Mode = 511; Component = '.' }
        @{ Case = 'an other-writable nested profile'; Mode = 511; Component = 'BrowserProfile/Default' }
    ) {
        $root = (New-Item -Path (Join-Path TestDrive: ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        & /usr/bin/chmod 700 -- $root
        $moduleDirectory = Join-Path $root '.config/PurviewInternals'
        $fixture = [IO.Path]::GetFullPath((Join-Path $moduleDirectory $Component))
        $null = New-Item -Path (Join-Path $moduleDirectory 'BrowserProfile/Default') -ItemType Directory -Force
        & /usr/bin/chmod 755 -- (Split-Path $moduleDirectory) $moduleDirectory (Join-Path $moduleDirectory 'BrowserProfile/Default')
        & /usr/bin/chmod 700 -- (Join-Path $moduleDirectory 'BrowserProfile')
        & /usr/bin/chmod ([Convert]::ToString($Mode, 8)) -- $fixture

        InModuleScope PurviewInternals -Parameters @{ FixtureHome = $root; Fixture = $fixture; Foreign = $Foreign; Unverifiable = $Unverifiable } {
            param($FixtureHome, $Fixture, $Foreign, $Unverifiable)
            $previousHome = $HOME
            try {
                Set-Variable -Name HOME -Scope Global -Value $FixtureHome -Force
                $script:fixtureMetadataPath = $Fixture
                if ($Foreign -or $Unverifiable) {
                    $script:fixtureOwner = [uint32](& /usr/bin/id -u)
                    Mock Get-PurviewLinuxPathMetadata { @{ Mode = 0x41c0; Owner = $script:fixtureOwner } }
                }
                if ($Foreign) {
                    Mock Get-PurviewLinuxPathMetadata { @{ Mode = 0x41c0; Owner = $script:fixtureOwner + 1 } } -ParameterFilter {
                        $Path -eq $script:fixtureMetadataPath
                    }
                }
                elseif ($Unverifiable) {
                    Mock Get-PurviewLinuxPathMetadata { $null } -ParameterFilter { $Path -eq $script:fixtureMetadataPath }
                }

                Mock Resolve-PurviewBrowserPath { '/offline-fixture/chromium' }
                Mock Start-PurviewBrowserProcess { throw 'Unexpected launch.' }
                Mock New-PurviewBrowserTemporaryProfile { throw 'Unexpected recovery.' }
                $failure = try { Invoke-PurviewBrowserAuthentication -ErrorAction Stop } catch { $_ }
                $failure.FullyQualifiedErrorId | Should -Match 'PurviewBrowserDefaultProfileUnsafe'
                $failure.Exception.Message | Should -Match 'PrivateSession.*new dedicated -ProfilePath'
                if ($Foreign -or $Unverifiable) {
                    Should -Invoke Get-PurviewLinuxPathMetadata -Times 1 -Exactly -ParameterFilter { $Path -eq $script:fixtureMetadataPath }
                }
                Should -Invoke Start-PurviewBrowserProcess -Times 0 -Exactly
                Should -Invoke New-PurviewBrowserTemporaryProfile -Times 0 -Exactly
            }
            finally { Set-Variable -Name HOME -Scope Global -Value $previousHome -Force }
        }

        (& /usr/bin/stat -c '%a' -- $fixture) | Should -Be ([Convert]::ToString($Mode, 8))
    }

    It 'stops <EntryPoint> for <Case> under <Action> without a caller try' -Skip:(-not $IsLinux) -ForEach @(
        @{ EntryPoint = 'Connect-PurviewPortal'; Case = 'invalid explicit executable'; Action = 'Ignore'; Invalid = $true }
        @{ EntryPoint = 'Connect-PurviewPortal'; Case = 'invalid explicit executable'; Action = 'SilentlyContinue'; Invalid = $true }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Case = 'invalid explicit executable'; Action = 'Ignore'; Invalid = $true }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Case = 'invalid explicit executable'; Action = 'SilentlyContinue'; Invalid = $true }
        @{ EntryPoint = 'Connect-PurviewPortal'; Case = 'unsafe default profile'; Action = 'Ignore' }
        @{ EntryPoint = 'Connect-PurviewPortal'; Case = 'unsafe default profile'; Action = 'SilentlyContinue' }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Case = 'unsafe default profile'; Action = 'Ignore' }
        @{ EntryPoint = 'Connect-PurviewPortalByBrowser'; Case = 'unsafe default profile'; Action = 'SilentlyContinue' }
    ) {
        $root = (New-Item -Path (Join-Path TestDrive: ([guid]::NewGuid().ToString())) -ItemType Directory).FullName
        & /usr/bin/chmod 700 -- $root
        if (-not $Invalid) {
            $profile = Join-Path $root '.config/PurviewInternals/BrowserProfile'
            $null = New-Item -Path $profile -ItemType Directory -Force
            & /usr/bin/chmod 755 -- (Join-Path $root '.config') (Split-Path $profile) $profile
        }

        $setup = {
            param($Manifest, $FixtureHome, $Invalid)
            Set-Variable -Name HOME -Scope Global -Value $FixtureHome -Force
            $global:fixtureLookups = 0
            $global:fixtureLaunches = 0
            $global:fixtureRecovery = 0
            $global:fixtureConnections = 0
            $module = Import-Module $Manifest -PassThru -ErrorAction Stop
            & $module {
                param($Invalid)
                if ($Invalid) {
                    function script:Find-PurviewLinuxSystemUtility {
                        param($Name)
                        $global:fixtureLookups++
                        '/offline-fixture/system-utility'
                    }
                }
                else {
                    function script:Resolve-PurviewBrowserPath {
                        param($BrowserPath)
                        '/offline-fixture/chromium'
                    }
                }
                function script:Start-PurviewBrowserProcess {
                    param($BrowserPath, $ArgumentList)
                    $global:fixtureLaunches++
                    throw 'Synthetic launch intercepted.'
                }
                function script:New-PurviewBrowserTemporaryProfile {
                    param($Prefix)
                    $global:fixtureRecovery++
                    throw 'Synthetic recovery intercepted.'
                }
                function script:Connect-PurviewAuthArtifactSet {
                    $global:fixtureConnections++
                    'Unexpected connection output.'
                }
            } $Invalid
        }
        $exercise = {
            param($EntryPoint, $Action, $MissingPath)
            $parameters = @{ ErrorAction = $Action }
            if ($MissingPath) { $parameters.BrowserPath = $MissingPath }
            & $EntryPoint @parameters
        }
        $runner = [powershell]::Create()
        try {
            $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest).AddArgument($root).AddArgument($Invalid).Invoke()
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()
            $missingPath = if ($Invalid) { Join-Path $root 'absent-browser' }
            $null = $runner.AddScript($exercise.ToString()).AddArgument($EntryPoint).AddArgument($Action).AddArgument($missingPath)
            $output = @()
            $failure = $null
            try { $output = @($runner.Invoke()) }
            catch { $failure = $_.Exception }
            $output | Should -BeNullOrEmpty
            $state = $runner.Runspace.SessionStateProxy
            $state.GetVariable('fixtureLookups') | Should -Be 0
            $state.GetVariable('fixtureLaunches') | Should -Be 0
            $state.GetVariable('fixtureRecovery') | Should -Be 0
            $state.GetVariable('fixtureConnections') | Should -Be 0
            $messages = @($runner.Streams.Error.Exception.Message)
            while ($failure) {
                $messages += $failure.Message
                $failure = $failure.InnerException
            }
            if ($Invalid) { ($messages -join ' ') | Should -Match 'specified browser executable was not found' }
            else { ($messages -join ' ') | Should -Match 'cannot verify a private, user-owned default Linux browser profile' }
        }
        finally { $runner.Dispose() }
    }

    It 'connects twice with the same Linux <Selection> profile through the public Browser parameter set' -Skip:(-not $IsLinux) -ForEach @(
        @{ Selection = 'default' }
        @{ Selection = 'existing owner-private'; Existing = $true }
        @{ Selection = 'caller-selected'; Explicit = $true }
    ) {
        $root = (New-Item -Path (Join-Path TestDrive: ('synthetic home ' + [guid]::NewGuid().ToString())) -ItemType Directory).FullName
        & /usr/bin/chmod 700 -- $root
        if ($Existing) {
            $existingProfile = Join-Path $root '.config/PurviewInternals/BrowserProfile'
            $null = New-Item -Path $existingProfile -ItemType Directory -Force
            & /usr/bin/chmod 755 -- (Join-Path $root '.config')
            & /usr/bin/chmod 700 -- (Split-Path $existingProfile) $existingProfile
        }
        InModuleScope PurviewInternals -Parameters @{ FixtureHome = $root; Explicit = $Explicit } {
            param($FixtureHome, $Explicit)
            $previousHome = $HOME
            $oldLocalAppData = $env:LOCALAPPDATA
            try {
                Set-Variable -Name HOME -Scope Global -Value $FixtureHome -Force
                $env:LOCALAPPDATA = $null
                $script:fixtureSelectedPath = if ($Explicit) { Join-Path $FixtureHome 'caller-chosen profile' } else {
                    Join-Path $FixtureHome '.config/PurviewInternals/BrowserProfile'
                }
                $script:fixtureMarker = Join-Path $script:fixtureSelectedPath 'synthetic-reuse-marker'
                $script:fixtureEverydayProfile = Join-Path $FixtureHome 'everyday profile'
                $null = New-Item -Path $script:fixtureEverydayProfile -ItemType Directory
                $everydayMarker = Join-Path $script:fixtureEverydayProfile 'synthetic-everyday-marker'
                Set-Content -LiteralPath $everydayMarker -Value 'everyday profile'
                $script:fixtureLaunches = 0
                $script:fixtureMarkerObserved = $false

                Mock Resolve-PurviewBrowserPath { '/offline-fixture/chromium' }
                Mock Get-PurviewUnusedTcpPort { 9222 }
                Mock Start-PurviewBrowserProcess {
                    $script:fixtureLaunches++
                    if ($script:fixtureLaunches -eq 2) {
                        $script:fixtureMarkerObserved = Test-Path -LiteralPath $script:fixtureMarker -PathType Leaf
                    }
                    [pscustomobject]@{ Id = 42 }
                }
                Mock Get-PurviewBrowserCdpVersion { [pscustomobject]@{ webSocketDebuggerUrl = 'ws://offline-fixture' } }
                Mock Test-PurviewBrowserAuthenticationCompletion { $true }
                Mock Get-PurviewBrowserCookieJar { throw 'Unexpected browser data access.' }
                Mock Stop-PurviewBrowserProcess {}
                Mock Connect-PurviewAuthArtifactSet { [pscustomobject]@{ BrowserPath = $BrowserPath; ProfilePath = $BrowserProfilePath } }

                $parameters = @{ ErrorAction = 'Stop' }
                if ($Explicit) { $parameters.ProfilePath = $script:fixtureSelectedPath }
                $first = Connect-PurviewPortal @parameters
                $null = New-Item -Path $script:fixtureMarker -ItemType File
                $second = Connect-PurviewPortal @parameters

                $first.ProfilePath | Should -Be $script:fixtureSelectedPath
                $second.ProfilePath | Should -Be $first.ProfilePath
                $second.BrowserPath | Should -Be '/offline-fixture/chromium'
                $script:fixtureMarkerObserved | Should -BeTrue
                Get-Content -LiteralPath $everydayMarker | Should -Be 'everyday profile'
                Should -Invoke Start-PurviewBrowserProcess -Times 2 -Exactly -ParameterFilter {
                    $BrowserPath -eq '/offline-fixture/chromium' -and
                    @($ArgumentList -like '--user-data-dir=*').Count -eq 1 -and
                    $ArgumentList -contains "--user-data-dir=$script:fixtureSelectedPath" -and
                    $ArgumentList -notcontains "--user-data-dir=$script:fixtureEverydayProfile" -and
                    $ArgumentList -contains '--profile-directory=Default' -and
                    $ArgumentList -notcontains '--inprivate'
                }
                Should -Invoke Get-PurviewBrowserCookieJar -Times 0 -Exactly
                Should -Invoke Stop-PurviewBrowserProcess -Times 2 -Exactly
                if ($Explicit) {
                    Test-Path -LiteralPath (Join-Path $FixtureHome '.config') | Should -BeFalse
                }
                else {
                    Test-Path -LiteralPath (Join-Path $script:fixtureSelectedPath 'Default') | Should -BeFalse
                }
                if (-not $Explicit -and ('System.IO.UnixFileMode' -as [type])) {
                    foreach ($directory in @($script:fixtureSelectedPath, (Split-Path $script:fixtureSelectedPath))) {
                        [int][System.IO.File]::GetUnixFileMode($directory) | Should -Be 448
                    }
                }
            }
            finally {
                $env:LOCALAPPDATA = $oldLocalAppData
                Set-Variable -Name HOME -Scope Global -Value $previousHome -Force
            }
        }
    }
}

Describe 'Invoke-PurviewBrowserAuthentication helpers' {
    It 'keeps Linux launcher stdout and stderr out of the operator console' -Skip:(-not $IsLinux) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $launcher = Join-Path $TestDrive 'synthetic launcher.sh'
        Set-Content -LiteralPath $launcher -Value @'
#!/bin/sh
[ "$1" = "synthetic argument with spaces" ] || exit 37
printf '%s\n' 'synthetic-browser-stdout-canary'
printf '%s\n' 'synthetic-browser-stderr-canary' >&2
head -c 262144 /dev/zero
head -c 262144 /dev/zero >&2
'@
        $exercise = Join-Path $TestDrive 'exercise.ps1'
        Set-Content -LiteralPath $exercise -Value @'
param($Manifest, $Launcher)
$ErrorActionPreference = 'Stop'
$module = Import-Module $Manifest -PassThru
& $module {
    param($Launcher)
    $process = Start-PurviewBrowserProcess -BrowserPath '/bin/sh' -ArgumentList @($Launcher, 'synthetic argument with spaces')
    try {
        if (-not $process.WaitForExit(10000)) {
            $process.Kill()
            throw 'Synthetic launcher did not exit.'
        }
        if ($process.ExitCode -ne 0) { throw 'Synthetic launcher did not receive its arguments.' }
        'synthetic launcher completed'
    }
    finally { Stop-PurviewBrowserProcess -Process $process }
} $Launcher
'@

        $output = @(& (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -File $exercise -Manifest $manifest -Launcher $launcher 2>&1)
        $LASTEXITCODE | Should -Be 0
        ($output -join "`n") | Should -Be 'synthetic launcher completed'
    }

    It 'releases Linux launcher descriptors in production cleanup without GC' -Skip:(-not $IsLinux) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $exercise = Join-Path $TestDrive 'check-descriptors.ps1'
        Set-Content -LiteralPath $exercise -Value @'
param($Manifest)
$ErrorActionPreference = 'Stop'
$module = Import-Module $Manifest -PassThru
& $module {
    function Invoke-InertLauncher {
        $process = Start-PurviewBrowserProcess -BrowserPath '/bin/true' -ArgumentList @('synthetic')
        try {
            if (-not $process.WaitForExit(10000)) { throw 'Synthetic launcher did not exit.' }
        }
        finally {
            Stop-PurviewBrowserProcess -Process $process
        }
    }

    foreach ($index in 1..6) { Invoke-InertLauncher }
    if (-not [GC]::TryStartNoGCRegion(128MB)) { throw 'The descriptor fixture requires a no-GC observation window.' }
    try {
        $before = @([IO.Directory]::EnumerateFileSystemEntries('/proc/self/fd')).Count
        foreach ($index in 1..30) { Invoke-InertLauncher }
        $after = @([IO.Directory]::EnumerateFileSystemEntries('/proc/self/fd')).Count
        [pscustomobject]@{ Before = $before; After = $after; Starts = 30 } | ConvertTo-Json -Compress
    }
    finally { [GC]::EndNoGCRegion() }
}
'@
        $output = @(& (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -File $exercise -Manifest $manifest 2>&1)
        $LASTEXITCODE | Should -Be 0
        $output.Count | Should -Be 1
        $receipt = [string]$output[0] | ConvertFrom-Json
        $receipt.Starts | Should -Be 30
        ($receipt.After - $receipt.Before) | Should -BeLessOrEqual 2
    }

    It 'cleans up a Linux launcher after partial drain initialization' -Skip:(-not $IsLinux) {
        InModuleScope PurviewInternals {
            $script:fixturePartialLauncherId = $null
            Mock Start-PurviewBrowserOutputDrain {
                $script:fixturePartialLauncherId = $Process.Id
                $null = $Process.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null, $CancellationToken)
                throw 'Synthetic drain initialization failure.'
            }
            try {
                { Start-PurviewBrowserProcess -BrowserPath '/bin/sleep' -ArgumentList @('30') -ErrorAction Stop } |
                    Should -Throw '*Synthetic drain initialization failure*'
                $script:fixturePartialLauncherId | Should -BeGreaterThan 0
                Get-Process -Id $script:fixturePartialLauncherId -ErrorAction Ignore | Should -BeNullOrEmpty
            }
            finally {
                if ($script:fixturePartialLauncherId) {
                    Stop-Process -Id $script:fixturePartialLauncherId -ErrorAction Ignore
                }
            }
        }
    }

    It 'preserves the original Linux start error when no process was created' -Skip:(-not $IsLinux) {
        InModuleScope PurviewInternals -Parameters @{ MissingLauncher = (Join-Path $TestDrive 'missing synthetic launcher') } {
            param($MissingLauncher)

            Mock Start-PurviewBrowserOutputDrain { throw 'Unexpected output drain.' }
            { Start-PurviewBrowserProcess -BrowserPath $MissingLauncher -ArgumentList @('synthetic') -ErrorAction Stop } |
                Should -Throw '*missing synthetic launcher*'
            Should -Invoke Start-PurviewBrowserOutputDrain -Exactly -Times 0
        }
    }

    It 'uses the expected private window argument for <Launcher>' -ForEach @(
        @{ Launcher = 'Linux Chromium'; Path = '/usr/bin/chromium'; Flag = '--incognito' }
        @{ Launcher = 'Linux Chrome'; Path = '/usr/bin/google-chrome-stable'; Flag = '--incognito' }
        @{ Launcher = 'Linux Brave'; Path = '/usr/bin/brave-browser'; Flag = '--incognito' }
        @{ Launcher = 'Linux Edge'; Path = '/usr/bin/microsoft-edge-stable'; Flag = '--inprivate' }
        @{ Launcher = 'Windows Chrome'; Path = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Flag = '--incognito' }
        @{ Launcher = 'Windows Edge'; Path = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'; Flag = '--inprivate' }
        @{ Launcher = 'macOS Chrome'; Path = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'; Flag = '--incognito' }
        @{ Launcher = 'macOS Chromium'; Path = '/Applications/Chromium.app/Contents/MacOS/Chromium'; Flag = '--incognito' }
        @{ Launcher = 'macOS Brave'; Path = '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser'; Flag = '--incognito' }
        @{ Launcher = 'macOS Edge'; Path = '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge'; Flag = '--inprivate' }
        @{ Launcher = 'custom wrapper'; Path = '/offline-fixture/chrome-wrapper'; Flag = '--inprivate' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ BrowserPath = $Path; Flag = $Flag } {
            param($BrowserPath, $Flag)
            $parameters = @{
                BrowserPath = $BrowserPath
                DebugPort = 9222
                ProfileDirectory = 'offline fixture profile'
                StartUrl = 'https://example.invalid/'
            }

            $privateArguments = Get-PurviewBrowserLaunchArgumentList @parameters -UsePrivateSession $true
            $privateFlags = @($privateArguments | Where-Object { $_ -in '--incognito', '--inprivate' })
            $privateFlags.Count | Should -Be 1
            $privateFlags[0] | Should -Be $Flag
            $privateArguments | Should -Contain '--user-data-dir=offline fixture profile'
            $privateArguments | Should -Contain '--new-window'

            $normalArguments = Get-PurviewBrowserLaunchArgumentList @parameters -UsePrivateSession $false
            ($normalArguments | Where-Object { $_ -in '--incognito', '--inprivate' }) | Should -BeNullOrEmpty
            $normalArguments | Should -Contain '--user-data-dir=offline fixture profile'
        }
    }

    It 'quotes browser arguments that contain spaces' {
        InModuleScope PurviewInternals {
            $result = Format-PurviewBrowserProcessArgumentList -Arguments @(
                '--user-data-dir=C:\Temp\Purview Browser Profile'
                '--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
                'https://purview.microsoft.com/start here'
            )

            $result | Should -Contain '--user-data-dir="C:\Temp\Purview Browser Profile"'
            $result | Should -Contain '--user-agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64)"'
            $result | Should -Contain '"https://purview.microsoft.com/start here"'
        }
    }

    It 'keeps -Reset on the profile refusal path and reserves -ResetWebSession for session replacement' {
        InModuleScope PurviewInternals {
            Mock Resolve-PurviewBrowserPath { throw 'Unexpected browser discovery' }
            Mock Invoke-PurviewIsolatedConnection { 'session reset' }

            foreach ($command in 'Connect-PurviewPortal', 'Connect-PurviewPortalByBrowser') {
                { & $command -Reset } | Should -Throw -ErrorId 'PurviewBrowserProfileResetUnsupported*'
                { & $command -ResetProfile } | Should -Throw -ErrorId 'PurviewBrowserProfileResetUnsupported*'
            }
            Should -Invoke Invoke-PurviewIsolatedConnection -Exactly -Times 0
            Connect-PurviewPortal -ResetWebSession | Should -Be 'session reset'
            Should -Invoke Invoke-PurviewIsolatedConnection -Exactly -Times 1 -ParameterFilter { $Settings.ResetWebSession }
            Should -Invoke Resolve-PurviewBrowserPath -Exactly -Times 0
        }
    }

    It 'refuses ResetProfile before accessing <Case>' -ForEach @(
        @{ Case = 'the default profile'; Path = ''; Private = $false; EntryPoint = 'Connect-PurviewPortal' }
        @{ Case = 'a caller-owned Linux profile'; Path = '/offline-fixture/existing-profile'; Private = $false; EntryPoint = 'Connect-PurviewPortal' }
        @{ Case = 'a browser-managed Windows path'; Path = 'C:\OfflineFixture\Edge\User Data'; Private = $false; EntryPoint = 'Connect-PurviewPortalByBrowser' }
        @{ Case = 'a Linux symlink-shaped path'; Path = '/offline-fixture/profile-link'; Private = $false; EntryPoint = 'Connect-PurviewPortalByBrowser' }
        @{ Case = 'a Windows junction-shaped path'; Path = '\\?\C:\OfflineFixture\profile-junction'; Private = $false; EntryPoint = 'Connect-PurviewPortalByBrowser' }
        @{ Case = 'a path with parent traversal'; Path = '../OfflineFixture/profile'; Private = $false; EntryPoint = 'Connect-PurviewPortal' }
        @{ Case = 'a drive-relative Windows path'; Path = 'C:OfflineFixture\profile'; Private = $false; EntryPoint = 'Connect-PurviewPortalByBrowser' }
        @{ Case = 'a UNC path with private mode requested'; Path = '\\offline-fixture\browser\profile'; Private = $true; EntryPoint = 'Connect-PurviewPortal' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Path = $Path; Private = $Private; EntryPoint = $EntryPoint } {
            param($Path, $Private, $EntryPoint)
            $script:fixtureDefault = 'TestDrive:/synthetic-default-profile'
            Mock Get-PurviewBrowserDefaultProfilePath { $script:fixtureDefault }
            Mock Get-PurviewBrowserMonotonicMilliseconds { 1000 }
            Mock Resolve-PurviewBrowserPath { 'synthetic browser' }
            Mock Test-Path { $true }
            Mock Remove-Item {}
            Mock New-Item {}
            Mock New-PurviewBrowserTemporaryProfile { 'TestDrive:/synthetic-temporary-profile' }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-Sleep {}
            Mock Start-PurviewBrowserProcess { throw 'Synthetic launch was intercepted.' }

            $arguments = @{ ResetProfile = $true; PrivateSession = $Private; ErrorAction = 'SilentlyContinue' }
            if ($Path) { $arguments.ProfilePath = $Path }
            $failure = try {
                & $EntryPoint @arguments
            }
            catch {
                $_
            }

            if (-not $Private) {
                $script:expectedPersistentTarget = if ($Path) { $Path } else { $script:fixtureDefault }
                Should -Invoke Remove-Item -Times 0 -Exactly -ParameterFilter { $LiteralPath -eq $script:expectedPersistentTarget }
            }
            Should -Invoke Remove-Item -Times 0 -Exactly
            Should -Invoke Test-Path -Times 0 -Exactly
            Should -Invoke Get-PurviewBrowserDefaultProfilePath -Times 0 -Exactly
            Should -Invoke Resolve-PurviewBrowserPath -Times 0 -Exactly
            Should -Invoke New-Item -Times 0 -Exactly
            Should -Invoke New-PurviewBrowserTemporaryProfile -Times 0 -Exactly
            Should -Invoke Start-PurviewBrowserProcess -Times 0 -Exactly
            $failure.FullyQualifiedErrorId.Split(',')[0] | Should -Be 'PurviewBrowserProfileResetUnsupported'
            $failure.TargetObject | Should -BeNullOrEmpty
            $failure.Exception.Message | Should -Match 'PrivateSession'
            $failure.Exception.Message | Should -Match 'ProfilePath'
        }
    }

    It 'stops <EntryPoint> with <Action> and no caller try in an isolated runspace' -ForEach @(
        foreach ($command in 'Connect-PurviewPortal', 'Connect-PurviewPortalByBrowser') {
            foreach ($mode in 'Default', 'Continue', 'Stop', 'SilentlyContinue', 'Ignore', 'Inquire') {
                @{ EntryPoint = $command; Action = $mode }
            }
        }
    ) {
        $manifest = Join-Path (Get-Module PurviewInternals).ModuleBase 'PurviewInternals.psd1'
        $runner = [powershell]::Create()
        try {
            $setup = {
                param($Manifest)
                $module = Import-Module $Manifest -PassThru -ErrorAction Stop
                & $module {
                    $script:resetFixtureCalls = [System.Collections.Generic.List[string]]::new()
                    function script:Resolve-PurviewBrowserPath {
                        $script:resetFixtureCalls.Add('resolve browser')
                        'synthetic browser'
                    }
                    function script:Test-Path {
                        $script:resetFixtureCalls.Add('access profile')
                        $true
                    }
                    function script:New-Item { $script:resetFixtureCalls.Add('create profile') }
                    function script:Remove-Item { $script:resetFixtureCalls.Add('delete profile') }
                    function script:New-PurviewBrowserTemporaryProfile {
                        $script:resetFixtureCalls.Add('create temporary profile')
                        'TestDrive:/synthetic-recovery'
                    }
                    function script:Get-PurviewUnusedTcpPort { 9222 }
                    function script:Start-Sleep {}
                    function script:Start-PurviewBrowserProcess {
                        $script:resetFixtureCalls.Add('launch browser')
                        [pscustomobject]@{ HasExited = $false }
                    }
                    function script:Stop-PurviewBrowserProcess { $script:resetFixtureCalls.Add('stop browser') }
                    function script:Get-PurviewBrowserCdpVersion { [pscustomobject]@{ webSocketDebuggerUrl = 'ws://synthetic' } }
                    function script:Get-PurviewBrowserPreferredTargetContext {
                        [pscustomobject]@{ WebSocketUrl = 'ws://synthetic'; EndpointClosed = $false }
                    }
                    function script:Get-PurviewBrowserCookieJar {
                        [pscustomobject]@{ name = 'sccauth'; value = 'fixture'; domain = '.purview.microsoft.com' }
                    }
                    function script:Connect-PurviewAuthArtifactSet {
                        $script:resetFixtureCalls.Add('publish connection')
                        [pscustomobject]@{ Connected = $true }
                    }
                }
            }
            $null = $runner.AddScript($setup.ToString()).AddArgument($manifest)
            $runner.Invoke() | Out-Null
            $runner.HadErrors | Should -BeFalse
            $runner.Commands.Clear()

            $call = {
                param($EntryPoint, $Action)
                $parameters = @{ ResetProfile = $true; ProfilePath = 'TestDrive:/synthetic-profile' }
                if ($Action -ne 'Default') { $parameters.ErrorAction = $Action }
                & $EntryPoint @parameters
            }
            $null = $runner.AddScript($call.ToString()).AddArgument($EntryPoint).AddArgument($Action)
            $output = @()
            $invocationFailure = $null
            try {
                $output = @($runner.Invoke())
            }
            catch {
                # This catch is in the test runspace, outside the caller being tested.
                $invocationFailure = $_.Exception
            }
            $errors = @($runner.Streams.Error)
            $runner.Commands.Clear()
            $runner.Streams.Error.Clear()
            $null = $runner.AddScript('& (Get-Module PurviewInternals) { $script:resetFixtureCalls.ToArray() }')
            $effects = @($runner.Invoke())
            $effects | Should -BeNullOrEmpty
            $output | Should -BeNullOrEmpty
            $errorIds = @($errors.FullyQualifiedErrorId)
            while ($invocationFailure) {
                if ($invocationFailure -is [System.Management.Automation.RuntimeException]) {
                    $errorIds += $invocationFailure.ErrorRecord.FullyQualifiedErrorId
                }
                $invocationFailure = $invocationFailure.InnerException
            }
            ($errorIds -join ',') | Should -Match 'PurviewBrowserProfileResetUnsupported'
        }
        finally {
            $runner.Dispose()
        }
    }

    It 'retries with a temporary private profile and preserves the explicit profile when TEMP is unset' {
        $configuredProfile = Join-Path $TestDrive 'configured profile'
        $null = New-Item -ItemType Directory -Path $configuredProfile
        $marker = Join-Path $configuredProfile 'marker'
        Set-Content -LiteralPath $marker -Value 'persistent fixture'

        InModuleScope PurviewInternals -Parameters @{ ConfiguredProfile = $configuredProfile; Marker = $marker } {
            param($ConfiguredProfile, $Marker)
            $script:launchArgumentSets = @()
            $script:nextProcessId = 100

            Mock Resolve-PurviewBrowserPath { 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
            Mock Start-Sleep { }
            Mock Stop-PurviewBrowserProcess {}

            $script:portIndex = 0
            Mock Get-PurviewUnusedTcpPort {
                $script:portIndex++
                if ($script:portIndex -eq 1) {
                    return 9222
                }

                return 9223
            }

            Mock Start-PurviewBrowserProcess {
                $script:launchArgumentSets += ,@($ArgumentList)
                if ($script:launchArgumentSets.Count -eq 2 -and ($IsLinux -or $IsMacOS) -and
                    [IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                    $profileArgument = $ArgumentList | Where-Object { $_ -like '--user-data-dir=*' }
                    $recoveryProfile = $profileArgument.Substring('--user-data-dir='.Length)
                    [int][IO.File]::GetUnixFileMode($recoveryProfile) | Should -Be 448 # Unix mode 0700
                }

                $process = [pscustomobject]@{
                    Id       = $script:nextProcessId
                    HasExited = $false
                }

                $script:nextProcessId++
                $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
                $null = $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {
                    param($TimeoutMilliseconds)
                    $this.HasExited = $true
                    return $true
                } -PassThru

                return $process
            }

            Mock Get-PurviewBrowserCdpVersion {
                param($Port, $TimeoutSeconds)

                if ($Port -eq 9222) {
                    throw "Timed out waiting for the browser DevTools endpoint on port $Port."
                }

                return [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }

            Mock Get-PurviewBrowserPreferredTargetContext {
                [pscustomobject]@{
                    Url          = 'https://purview.microsoft.com/'
                    Title        = 'Microsoft Purview'
                    Type         = 'page'
                    WebSocketUrl = 'ws://purview-browser'
                }
            }

            Mock Get-PurviewBrowserCookieJar {
                @(
                    [pscustomobject]@{
                        name   = 'sccauth'
                        value  = 'scc-cookie'
                        domain = '.purview.microsoft.com'
                    }
                )
            }

            $savedTemp = $env:TEMP
            $savedTmpDir = $env:TMPDIR
            $savedTmp = $env:TMP
            try {
                $env:TEMP = $null
                $env:TMPDIR = Split-Path $ConfiguredProfile
                $env:TMP = Split-Path $ConfiguredProfile
                $result = Invoke-PurviewBrowserAuthentication -ProfilePath $ConfiguredProfile -TimeoutSeconds 30 -ResetProfile:$false -WarningAction SilentlyContinue
            }
            finally {
                $env:TEMP = $savedTemp
                $env:TMPDIR = $savedTmpDir
                $env:TMP = $savedTmp
            }

            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
            $result.Cookies.Count | Should -Be 1
            $result.Cookies[0].name | Should -Be 'sccauth'
            $script:launchArgumentSets.Count | Should -Be 2
            $script:launchArgumentSets[0] | Should -Contain "--user-data-dir=$ConfiguredProfile"
            $script:launchArgumentSets[0] | Should -Not -Contain '--inprivate'
            $script:launchArgumentSets[1] | Should -Contain '--inprivate'
            $recoveryArgument = $script:launchArgumentSets[1] | Where-Object { $_ -like '--user-data-dir=*' }
            $recoveryProfile = $recoveryArgument.Substring('--user-data-dir='.Length)
            $result.ProfilePath | Should -BeNullOrEmpty
            Split-Path -Leaf $recoveryProfile | Should -Match '^PurviewInternals-Browser-Retry-.+'
            Test-Path -LiteralPath $recoveryProfile | Should -BeTrue
            Get-Content -LiteralPath $Marker | Should -Be 'persistent fixture'
            Should -Invoke Stop-PurviewBrowserProcess -Times 2 -Exactly
        }
    }

    It 'uses the Unix TMPDIR and retains a launched private profile in Unix TMPDIR on <Outcome>' -Skip:(-not ($IsLinux -or $IsMacOS)) -ForEach @(
        @{ Outcome = 'success'; Fail = $false }
        @{ Outcome = 'failure'; Fail = $true }
    ) {
        $tempRoot = Join-Path $TestDrive "temporary root for private profile $Outcome"
        $null = New-Item -ItemType Directory -Path $tempRoot
        $savedTemp = $env:TEMP
        $savedTmpDir = $env:TMPDIR

        try {
            $env:TEMP = $null
            $env:TMPDIR = $tempRoot
            InModuleScope PurviewInternals -Parameters @{ TempRoot = $tempRoot; Fail = $Fail } {
                param($TempRoot, $Fail)
                $script:launchedPrivateProfile = $null
                $script:privateProfileExistedAtLaunch = $false
                $script:privateProfileMode = $null

                Mock Resolve-PurviewBrowserPath { '/offline-fixture/chromium' }
                Mock Get-PurviewUnusedTcpPort { 9222 }
                Mock Start-Sleep { }
                Mock Stop-PurviewBrowserProcess {}
                Mock Start-PurviewBrowserProcess {
                    $ArgumentList | Should -Contain '--incognito'
                    $ArgumentList | Should -Not -Contain '--inprivate'
                    $profileArgument = $ArgumentList | Where-Object { $_ -like '--user-data-dir=*' }
                    $script:launchedPrivateProfile = $profileArgument.Substring('--user-data-dir='.Length)
                    $script:privateProfileExistedAtLaunch = Test-Path -LiteralPath $script:launchedPrivateProfile -PathType Container
                    if ([IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                        $script:privateProfileMode = [IO.File]::GetUnixFileMode($script:launchedPrivateProfile)
                    }
                    [pscustomobject]@{ Id = 100; HasExited = $false }
                }
                Mock Get-PurviewBrowserCdpVersion {
                    [pscustomobject]@{ webSocketDebuggerUrl = 'ws://purview-browser' }
                }
                Mock Get-PurviewBrowserPreferredTargetContext {
                    [pscustomobject]@{ WebSocketUrl = 'ws://purview-browser' }
                }
                Mock Get-PurviewBrowserCookieJar {
                    [pscustomobject]@{ name = 'sccauth'; value = 'scc-cookie'; domain = '.purview.microsoft.com' }
                }

                if ($Fail) {
                    Mock Get-PurviewBrowserCdpVersion { throw 'Synthetic DevTools startup failure.' }
                    { Invoke-PurviewBrowserAuthentication -PrivateSession -TimeoutSeconds 30 -WarningAction SilentlyContinue } |
                        Should -Throw '*failed at DevToolsStartup*'
                }
                else {
                    $result = Invoke-PurviewBrowserAuthentication -PrivateSession -TimeoutSeconds 30 -WarningAction SilentlyContinue
                    $result.SccAuthCookieValue | Should -Be 'scc-cookie'
                    $result.ProfilePath | Should -BeNullOrEmpty
                }

                $script:privateProfileExistedAtLaunch | Should -BeTrue
                (Split-Path -Parent $script:launchedPrivateProfile) | Should -Be $TempRoot
                (Split-Path -Leaf $script:launchedPrivateProfile) | Should -Match '^PurviewInternals-Browser-.+'
                if ([IO.File].GetMethod('GetUnixFileMode', [type[]]@([string]))) {
                    [int]$script:privateProfileMode | Should -Be 448
                }
                Test-Path -LiteralPath $script:launchedPrivateProfile | Should -BeTrue
                Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
            }
        }
        finally {
            $env:TMPDIR = $savedTmpDir
            $env:TEMP = $savedTemp
        }
    }

    It 'keeps polling after an empty first poll when the starter exits and DevTools stays reachable' {
        InModuleScope PurviewInternals {
            Mock Resolve-PurviewBrowserPath { 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
            Mock Get-PurviewBrowserDefaultProfilePath { 'C:\PurviewBrowserProfile' }
            Mock Test-Path { $false }
            Mock New-Item { }
            Mock Remove-Item { }
            Mock Start-Sleep { }
            Mock Stop-PurviewBrowserProcess { }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-PurviewBrowserProcess {
                $process = [pscustomobject]@{
                    Id        = 100
                    HasExited = $true
                }

                $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
                return $process
            }
            Mock Get-PurviewBrowserCdpVersion {
                [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }
            Mock Get-PurviewBrowserTargetList {
                [pscustomobject]@{
                    url          = 'https://purview.microsoft.com/'
                    title        = 'Microsoft Purview'
                    type         = 'page'
                    webSocketDebuggerUrl = 'ws://purview-browser'
                }
            }
            $script:pollCount = 0
            Mock Get-PurviewBrowserCookieJar {
                $script:pollCount++
                if ($script:pollCount -eq 1) {
                    return @()
                }
                @(
                    [pscustomobject]@{
                        name   = 'sccauth'
                        value  = 'scc-cookie'
                        domain = '.purview.microsoft.com'
                    }
                )
            }

            $result = Invoke-PurviewBrowserAuthentication -TimeoutSeconds 30
            $result.SccAuthCookieValue | Should -Be 'scc-cookie'
            Should -Invoke Get-PurviewBrowserTargetList -Times 2 -Exactly
            Should -Invoke Get-PurviewBrowserCookieJar -Times 2 -Exactly
            Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Remove-Item -Times 0 -Exactly
        }
    }

    It 'reports <Status> with fixed diagnostics and no second launch' -ForEach @(
        @{ Status = 'timeout'; EndpointClosed = $false; LauncherExited = $true; ErrorId = 'PurviewBrowserSignInTimedOut' }
        @{ Status = 'endpoint loss after launcher exit'; EndpointClosed = $true; LauncherExited = $true; ErrorId = 'PurviewBrowserEndpointUnavailable' }
        @{ Status = 'endpoint loss while the launcher is alive'; EndpointClosed = $true; LauncherExited = $false; ErrorId = 'PurviewBrowserEndpointUnavailable' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Profile = $TestDrive; EndpointClosed = $EndpointClosed; LauncherExited = $LauncherExited; ExpectedError = $ErrorId } {
            param($Profile, $EndpointClosed, $LauncherExited, $ExpectedError)
            $script:refuseTargetConnection = $EndpointClosed
            $script:launcherExited = $LauncherExited
            $script:now = 1000
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:now }
            Mock Resolve-PurviewBrowserPath { 'fake browser executable' }
            Mock Get-PurviewUnusedTcpPort { 9222 }
            Mock Start-Sleep { $script:now += $Milliseconds }
            Mock Stop-PurviewBrowserProcess {}
            Mock Start-PurviewBrowserProcess { [pscustomobject]@{ HasExited = $script:launcherExited } }
            Mock Get-PurviewBrowserCdpVersion { [pscustomobject]@{ webSocketDebuggerUrl = 'ws://purview-browser' } }
            Mock Get-PurviewBrowserTargetList {
                if ($script:refuseTargetConnection) {
                    throw [System.Net.Sockets.SocketException]::new([int][System.Net.Sockets.SocketError]::ConnectionRefused)
                }

                [pscustomobject]@{
                    webSocketDebuggerUrl = 'ws://purview-browser'
                    url = 'https://example.test/callback?test=private-url-marker'
                    title = 'private-title-marker'
                    type = 'page'
                }
            }
            Mock Get-PurviewBrowserCookieJar {
                $script:now += 28000
                throw 'private-exception-marker'
            }

            $browserParameters = if ($EndpointClosed) { @{ ProfilePath = $Profile } } else { @{ PrivateSession = $true } }
            $emitted = [System.Collections.Generic.List[object]]::new()
            try {
                Invoke-PurviewBrowserAuthentication @browserParameters -TimeoutSeconds 30 -Verbose 4>&1 |
                    ForEach-Object { $emitted.Add($_) }
            }
            catch {
                $emitted.Add($_)
            }

            @($emitted | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 1
            $emitted[$emitted.Count - 1].FullyQualifiedErrorId.Split(',')[0] | Should -Be $ExpectedError
            ($emitted -join ' ') | Should -Not -Match 'private-(url|title|exception)-marker'
            $diagnostic = $emitted[$emitted.Count - 1].TargetObject
            ($diagnostic.PSObject.Properties.Name -join ',') | Should -Be 'Attempt,Stage,ElapsedMilliseconds'
            $diagnostic.Stage | Should -Be 'InteractiveSignIn'
            $diagnostic.Attempt | Should -Be 1
            $diagnostic.ElapsedMilliseconds | Should -Be $(if ($EndpointClosed) { 2000 } else { 30000 })
            Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
            Should -Invoke Stop-PurviewBrowserProcess -Times 1 -Exactly
            if ($EndpointClosed) {
                $emitted[$emitted.Count - 1].Exception.Message | Should -Match 'endpoint became unavailable after 2000 ms'
                Should -Invoke Get-PurviewBrowserCookieJar -Times 0 -Exactly
            }
        }
    }

    It 'prefers Purview pages when selecting a DevTools target' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewBrowserCdpRead {
                @(
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://example.com/'
                        title = 'Example'
                        webSocketDebuggerUrl = 'ws://example'
                    }
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://purview.microsoft.com/settings/application-settings/cc'
                        title = 'Purview'
                        webSocketDebuggerUrl = 'ws://purview'
                    }
                )
            }

            $result = Get-PurviewBrowserPreferredTargetContext -Port 9222 -DeadlineMilliseconds ((Get-PurviewBrowserMonotonicMilliseconds) + 2000) -FallbackWebSocketUrl 'ws://fallback'
            $result.WebSocketUrl | Should -Be 'ws://purview'
            $result.Url | Should -Be 'https://purview.microsoft.com/settings/application-settings/cc'
        }
    }

    It 'prefers web pages over extension targets when no Purview page is available yet' {
        InModuleScope PurviewInternals {
            Mock Invoke-PurviewBrowserCdpRead {
                @(
                    [pscustomobject]@{
                        type = 'page'
                        url = 'chrome-extension://abc123/background.html'
                        title = 'Extension'
                        webSocketDebuggerUrl = 'ws://extension'
                    }
                    [pscustomobject]@{
                        type = 'page'
                        url = 'https://login.microsoftonline.com/common/oauth2/authorize'
                        title = 'Sign in'
                        webSocketDebuggerUrl = 'ws://login'
                    }
                )
            }

            $result = Get-PurviewBrowserPreferredTargetContext -Port 9222 -DeadlineMilliseconds ((Get-PurviewBrowserMonotonicMilliseconds) + 2000) -FallbackWebSocketUrl 'ws://fallback'
            $result.WebSocketUrl | Should -Be 'ws://login'
            $result.Url | Should -Be 'https://login.microsoftonline.com/common/oauth2/authorize'
        }
    }

    It 'prefers ESTSAUTHPERSISTENT over other ESTS cookies' {
        InModuleScope PurviewInternals {
            $result = Get-PurviewBestBrowserEstsCookie -Cookies @(
                [pscustomobject]@{
                    name = 'ESTSAUTH'
                    value = 'short-cookie'
                }
                [pscustomobject]@{
                    name = 'ESTSAUTHPERSISTENT'
                    value = 'preferred-cookie'
                }
            )

            $result.value | Should -Be 'preferred-cookie'
        }
    }

    It 'uses monotonic time for ESTS grace and leaves time to complete before the deadline' -ForEach @(
        @{ Now = 30000; Deadline = 600000; Expected = $false }
        @{ Now = 50000; Deadline = 600000; Expected = $true }
        @{ Now = 28000; Deadline = 30000; Expected = $true }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Now = $Now; Deadline = $Deadline; Expected = $Expected } {
            param($Now, $Deadline, $Expected)
            $script:now = $Now
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:now }

            Test-PurviewBrowserAuthenticationCompletion -EstsCookie @{ name = 'fixture' } -FirstEstsCookieObservedAtMilliseconds 0 -DeadlineMilliseconds $Deadline -PollIntervalMilliseconds 2000 |
                Should -Be $Expected
        }
    }

    It 'shares one browser deadline for <Case>' -ForEach @(
        @{ Case = 'expiry before launch'; Scenario = 'Preparation'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 0; Stage = 'ProfilePreparation' }
        @{ Case = 'slow launch'; Scenario = 'Launch'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 1; Stage = 'BrowserLaunch' }
        @{ Case = 'launcher returns no process'; Scenario = 'NoProcess'; ErrorId = 'PurviewBrowserSignInFailed'; Launches = 2; Stage = 'BrowserLaunch' }
        @{ Case = 'expiry waiting for DevTools startup'; Scenario = 'DevTools'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 1; Stage = 'DevToolsStartup' }
        @{ Case = 'expiry during first-attempt cleanup'; Scenario = 'Cleanup'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 1; Stage = 'AttemptStart' }
        @{ Case = 'expiry while waiting for the target'; Scenario = 'Target'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 1; Stage = 'InteractiveSignIn' }
        @{ Case = 'a result arriving after expiry'; Scenario = 'LateResult'; ErrorId = 'PurviewBrowserSignInTimedOut'; Launches = 1; Stage = 'InteractiveSignIn' }
        @{ Case = 'explicit cancellation'; Scenario = 'Cancel'; ErrorId = 'PurviewBrowserSignInCancelled'; Launches = 1; Stage = 'InteractiveSignIn' }
        @{ Case = 'ordinary recovery with time remaining'; Scenario = 'Recovery'; ErrorId = ''; Launches = 2 }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Profile = $TestDrive; Scenario = $Scenario; ErrorId = $ErrorId; Launches = $Launches; Stage = $Stage
        } {
            param($Profile, $Scenario, $ErrorId, $Launches, $Stage)
            $script:now = 1000
            $script:scenario = $Scenario
            $script:starts = 0
            $script:deadlines = @()
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:now }
            Mock Resolve-PurviewBrowserPath { 'synthetic browser executable' }
            Mock Get-PurviewUnusedTcpPort {
                if ($script:scenario -eq 'Preparation') { $script:now = 31000 }
                9222
            }
            Mock New-PurviewBrowserTemporaryProfile { 'synthetic recovery profile' }
            Mock Start-Sleep { $script:now += $Milliseconds }
            Mock Start-PurviewBrowserProcess {
                $script:starts++
                if ($script:scenario -eq 'Launch') {
                    $script:now = 31000
                }
                if ($script:scenario -eq 'NoProcess') {
                    $script:now += 500
                    return
                }

                [pscustomobject]@{ HasExited = $false }
            }
            Mock Get-PurviewBrowserCdpVersion {
                $script:deadlines += $DeadlineMilliseconds
                if ($script:scenario -eq 'DevTools') {
                    $script:now = 31000
                    throw [TimeoutException]::new('synthetic-devtools-detail')
                }
                if ($script:scenario -in @('Cleanup', 'Recovery') -and $script:starts -eq 1) {
                    $script:now = 21000
                    throw [TimeoutException]::new('synthetic startup timeout')
                }
                [pscustomobject]@{ webSocketDebuggerUrl = 'ws://synthetic-browser' }
            }
            Mock Stop-PurviewBrowserProcess {
                if ($script:scenario -in @('Cleanup', 'Recovery') -and $script:starts -eq 1) {
                    $script:now = if ($script:scenario -eq 'Cleanup') { 31000 } else { 25000 }
                }
            }
            Mock Get-PurviewBrowserPreferredTargetContext {
                $script:deadlines += $DeadlineMilliseconds
                if ($script:scenario -eq 'Target') { $script:now = 31000 }
                if ($script:scenario -eq 'Cancel') { throw [OperationCanceledException]::new('synthetic-cancel-detail') }
                [pscustomobject]@{ WebSocketUrl = 'ws://synthetic-browser'; EndpointClosed = $false }
            }
            Mock Get-PurviewBrowserCookieJar {
                $script:deadlines += $DeadlineMilliseconds
                if ($script:scenario -eq 'LateResult') { $script:now = 31000 }
                [pscustomobject]@{ name = 'sccauth'; value = 'success-fixture'; domain = '.purview.microsoft.com' }
            }

            $outcome = try {
                Invoke-PurviewBrowserAuthentication -ProfilePath $Profile -TimeoutSeconds 30
            }
            catch {
                $_
            }

            if ($ErrorId) {
                $outcome.FullyQualifiedErrorId.Split(',')[0] | Should -Be $ErrorId
                $outcome.Exception.Message | Should -Not -Match 'synthetic-(cancel|devtools)-detail'
                $diagnostic = $outcome.TargetObject
                ($diagnostic.PSObject.Properties.Name -join ',') | Should -Be 'Attempt,Stage,ElapsedMilliseconds'
                $diagnostic.Stage | Should -Be $Stage
                $diagnostic.Attempt | Should -Be $(if ($Scenario -in @('Cleanup', 'NoProcess')) { 2 } else { 1 })
                $diagnostic.ElapsedMilliseconds | Should -BeOfType ([long])
                $diagnostic.ElapsedMilliseconds | Should -Be ($script:now - 1000)
                $expectedRecovery = [int]($Scenario -eq 'NoProcess')
                Should -Invoke New-PurviewBrowserTemporaryProfile -Times $expectedRecovery -Exactly
                $expectedPolls = [int]($Scenario -eq 'LateResult')
                Should -Invoke Get-PurviewBrowserCookieJar -Times $expectedPolls -Exactly
                if ($Scenario -in @('Preparation', 'Launch', 'NoProcess')) {
                    Should -Invoke Get-PurviewBrowserCdpVersion -Times 0 -Exactly
                }
            }
            else {
                $outcome.SccAuthCookieValue | Should -Be 'success-fixture'
                $script:deadlines.Count | Should -Be 4
                Should -Invoke New-PurviewBrowserTemporaryProfile -Times 1 -Exactly
            }

            foreach ($value in $script:deadlines) { $value | Should -Be 31000 }
            Should -Invoke Start-PurviewBrowserProcess -Times $Launches -Exactly
            $expectedStops = if ($Scenario -eq 'NoProcess') { 0 } else { $Launches }
            Should -Invoke Stop-PurviewBrowserProcess -Times $expectedStops -Exactly
        }
    }

    It 'clips DevTools startup reads and delays to the shorter remaining budget' {
        InModuleScope PurviewInternals {
            $script:now = 1000
            $script:delays = @()
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:now }
            Mock Start-Sleep { $script:delays += $Milliseconds; $script:now += $Milliseconds }
            Mock Invoke-PurviewBrowserCdpRead { throw 'synthetic endpoint unavailable' }

            { Get-PurviewBrowserCdpVersion -Port 9222 -TimeoutSeconds 20 -DeadlineMilliseconds 1721 } |
                Should -Throw '*startup did not complete in time*'
            Should -Invoke Invoke-PurviewBrowserCdpRead -Times 2 -Exactly -ParameterFilter {
                $Path -eq 'version' -and $DeadlineMilliseconds -eq 1721
            }
            ($script:delays -join ',') | Should -Be '500,221'
        }
    }

    It 'retains the existing local target lookup for browser context reads' {
        InModuleScope PurviewInternals {
            $script:now = 1000
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:now }
            Mock Invoke-PurviewBrowserCdpRead {
                if ($Path -eq 'version') { return [pscustomobject]@{ webSocketDebuggerUrl = 'ws://synthetic-browser' } }
                [pscustomobject]@{ type = 'page'; url = 'https://purview.microsoft.com/'; webSocketDebuggerUrl = 'ws://synthetic-page' }
            }

            (Get-PurviewBrowserCdpVersion -Port 9222 -TimeoutSeconds 20).webSocketDebuggerUrl | Should -Be 'ws://synthetic-browser'
            (Get-PurviewBrowserPreferredTargetContext -Port 9222 -FallbackWebSocketUrl 'ws://synthetic-browser').WebSocketUrl |
                Should -Be 'ws://synthetic-page'
            Should -Invoke Invoke-PurviewBrowserCdpRead -Times 1 -Exactly -ParameterFilter {
                $Path -eq 'list' -and $DeadlineMilliseconds -eq 3000
            }
        }
    }

    It 'bounds a stalled loopback HTTP read with the remaining browser budget' {
        InModuleScope PurviewInternals {
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
            $listener.Start()
            try {
                $timer = [System.Diagnostics.Stopwatch]::StartNew()
                $deadline = (Get-PurviewBrowserMonotonicMilliseconds) + 200
                $errorRecord = try {
                    Invoke-PurviewBrowserCdpRead -Port $listener.LocalEndpoint.Port -Path version -DeadlineMilliseconds $deadline
                }
                catch {
                    $_
                }
                $errorRecord.Exception | Should -BeOfType ([TimeoutException])
                $timer.ElapsedMilliseconds | Should -BeLessThan 1500
            }
            finally {
                $listener.Stop()
            }
        }
    }

    It 'bounds a stalled local WebSocket with the <Budget> budget' -ForEach @(
        @{ Budget = 'sign-in' }
        @{ Budget = 'cleanup' }
    ) {
        InModuleScope PurviewInternals -Parameters @{ Budget = $Budget } {
            param($Budget)
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
            $listener.Start()
            try {
                # The listener accepts a TCP handshake through its backlog and deliberately sends no response.
                $timer = [System.Diagnostics.Stopwatch]::StartNew()
                $parameters = if ($Budget -eq 'sign-in') {
                    @{ DeadlineMilliseconds = (Get-PurviewBrowserMonotonicMilliseconds) + 200 }
                }
                else {
                    @{ TimeoutMilliseconds = 200 }
                }
                $failure = try {
                    Invoke-PurviewBrowserDevToolsCommand -WebSocketUrl "ws://127.0.0.1:$($listener.LocalEndpoint.Port)" -Method 'Browser.close' @parameters
                }
                catch {
                    $_
                }
                $timer.Stop()
                $failure.Exception | Should -BeOfType ([TimeoutException])
                $failure.Exception.Message | Should -Be 'The browser DevTools command timed out.'
                $timer.ElapsedMilliseconds | Should -BeLessThan 1500
            }
            finally {
                $listener.Stop()
            }
        }
    }

    It 'preserves the primary outcome and orders cleanup for <Case>' -ForEach @(
        @{ Case = 'private launcher exits'; Wait = 'Exited'; Warn = $true; Sequence = 'launch,close,wait' }
        @{ Case = 'private shutdown wait throws'; Wait = 'Throws'; Warn = $true; Sequence = 'launch,close,wait' }
        @{ Case = 'forced stop times out'; Wait = 'Pending'; Warn = $true; Sequence = 'launch,close,wait,force,wait' }
        @{ Case = 'prelaunch private removal fails'; BeforeLaunch = $true; DenyRemoval = $true; Remove = 1; Warn = $true; Sequence = 'remove' }
        @{ Case = 'persistent profile with confirmed process exit'; Wait = 'Exited'; Persistent = $true; Sequence = 'launch,close,wait' }
        @{ Case = 'persistent profile with failed exit wait'; Wait = 'Throws'; Persistent = $true; Sequence = 'launch,close,wait' }
        @{ Case = 'successful sign-in with failed exit wait'; Wait = 'Throws'; Completed = $true; Warn = $true; Sequence = 'launch,close,wait' }
        @{ Case = 'private startup expires before launch'; BeforeLaunch = $true; Remove = 1; Sequence = 'remove' }
        @{ Case = 'private launcher throws before returning a handle'; PartialLaunch = $true; Warn = $true; Sequence = 'launch' }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Wait = $Wait; Persistent = [bool]$Persistent
            Warn = [bool]$Warn; DenyRemoval = [bool]$DenyRemoval; Remove = [int]$Remove; Sequence = $Sequence
            Completed = [bool]$Completed; BeforeLaunch = [bool]$BeforeLaunch; PartialLaunch = [bool]$PartialLaunch
        } {
            param($Wait, $Persistent, $Warn, $DenyRemoval, $Remove, $Sequence, $Completed, $BeforeLaunch, $PartialLaunch)
            $script:fixtureTime = 1000L
            $script:fixtureCleanupOrder = [System.Collections.Generic.List[string]]::new()
            $script:fixtureWait = $Wait
            $script:fixtureDenyRemoval = $DenyRemoval
            $script:fixtureCompleted = $Completed
            $script:fixtureBeforeLaunch = $BeforeLaunch
            $script:fixturePartialLaunch = $PartialLaunch

            Mock Resolve-PurviewBrowserPath { '/offline-fixture/browser' }
            Mock New-PurviewBrowserTemporaryProfile { '/offline-fixture/private-profile-canary' }
            Mock Test-Path { $true }
            Mock Get-PurviewUnusedTcpPort {
                if ($script:fixtureBeforeLaunch) { $script:fixtureTime = 31000L }
                9222
            }
            Mock Get-PurviewBrowserMonotonicMilliseconds { $script:fixtureTime }
            Mock Start-Sleep { $script:fixtureTime += $Milliseconds }
            Mock Start-PurviewBrowserProcess {
                $script:fixtureCleanupOrder.Add('launch')
                if ($script:fixturePartialLaunch) { throw 'partial-launch-canary' }
                [pscustomobject]@{ Id = 42; HasExited = $false }
            }
            Mock Get-PurviewBrowserCdpVersion { @{ webSocketDebuggerUrl = 'ws://offline-browser-canary' } }
            Mock Get-PurviewBrowserPreferredTargetContext {
                if (-not $script:fixtureCompleted) { throw [OperationCanceledException]::new('cancel-canary') }
                @{ WebSocketUrl = 'ws://offline-page-canary'; EndpointClosed = $false }
            }
            Mock Get-PurviewBrowserCookieJar {
                $WebSocketUrl | Should -Be 'ws://offline-page-canary'
                [pscustomobject]@{ name = 'sccauth'; value = 'synthetic'; domain = 'purview.microsoft.com' }
            }
            Mock Invoke-PurviewBrowserDevToolsCommand {
                $Method | Should -Be 'Browser.close'
                $WebSocketUrl | Should -Be 'ws://offline-browser-canary'
                $script:fixtureCleanupOrder.Add('close')
            }
            Mock Wait-PurviewBrowserProcessExit {
                $script:fixtureCleanupOrder.Add('wait')
                if ($script:fixtureWait -eq 'Throws') { throw 'wait-error-canary' }
                return $script:fixtureWait -eq 'Exited'
            }
            Mock Stop-Process { $script:fixtureCleanupOrder.Add('force') }
            Mock Invoke-PurviewBrowserCdpRead { throw 'Unexpected cleanup probe.' }
            Mock Remove-Item {
                $LiteralPath | Should -Be '/offline-fixture/private-profile-canary'
                $script:fixtureCleanupOrder.Add('remove')
                if ($script:fixtureDenyRemoval) { throw 'remove-error-canary' }
            }
            Mock Connect-PurviewAuthArtifactSet {
                if (-not $script:fixtureCompleted) { throw 'Unexpected connection adoption.' }
                [pscustomobject]@{ ConnectedFixture = $true }
            }

            $parameters = if ($Persistent) { @{ ProfilePath = '/offline-fixture/persistent-profile-canary' } }
                else { @{ PrivateSession = $true } }
            $emitted = [System.Collections.Generic.List[object]]::new()
            $failure = try {
                Connect-PurviewPortal @parameters -TimeoutSeconds 30 -SkipValidation -ErrorAction Stop -WarningAction Stop 3>&1 |
                    ForEach-Object { $emitted.Add($_) }
            }
            catch { $_ }

            $warnings = @($emitted | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $results = @($emitted | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })
            if ($Completed) {
                $failure | Should -BeNullOrEmpty
                $results.Count | Should -Be 1
                $results[0].ConnectedFixture | Should -BeTrue
            }
            else {
                $expectedError = if ($BeforeLaunch) { 'PurviewBrowserSignInTimedOut' }
                    elseif ($PartialLaunch) { 'PurviewBrowserSignInFailed' }
                    else { 'PurviewBrowserSignInCancelled' }
                $expectedStage = if ($BeforeLaunch) { 'ProfilePreparation' }
                    elseif ($PartialLaunch) { 'BrowserLaunch' }
                    else { 'InteractiveSignIn' }
                $failure.FullyQualifiedErrorId | Should -BeLike "$expectedError*"
                $failure.TargetObject.Stage | Should -Be $expectedStage
                $failure.Exception.Message | Should -Not -Match 'canary'
                $results | Should -BeNullOrEmpty
            }
            ($script:fixtureCleanupOrder -join ',') | Should -Be $Sequence
            Should -Invoke Start-PurviewBrowserProcess -Times ([int](-not $BeforeLaunch)) -Exactly
            Should -Invoke Remove-Item -Times $Remove -Exactly
            Should -Invoke Invoke-PurviewBrowserCdpRead -Times 0 -Exactly
            Should -Invoke Connect-PurviewAuthArtifactSet -Times ([int]$Completed) -Exactly
            $warnings.Count | Should -Be ([int]$Warn)
            if ($Warn) {
                $warnings[0] | Should -BeOfType ([System.Management.Automation.WarningRecord])
                $marker = if ($DenyRemoval) { 'PurviewTemporaryProfileCleanupIncomplete:' } else { 'PurviewTemporaryProfileRetained:' }
                $warnings[0].Message.StartsWith($marker, [StringComparison]::Ordinal) | Should -BeTrue
                $warnings[0].Message | Should -Match 'Get-Help Connect-PurviewPortal -Full'
                $warnings[0].Message | Should -Not -Match 'canary|offline-fixture|ws://'
                if (-not $DenyRemoval) { $warnings[0].Message | Should -Match 'Close any dedicated window' }
            }
        }
    }

    It 'reports <Outcome> before DevTools is available and stops the private launcher' -Skip:(-not $IsLinux -or -not [IO.File]::Exists('/bin/sleep')) -ForEach @(
        @{ Outcome = 'cancellation'; Cancel = $true; ErrorId = 'PurviewBrowserSignInCancelled'; Elapsed = 0 }
        @{ Outcome = 'startup timeout'; Cancel = $false; ErrorId = 'PurviewBrowserSignInTimedOut'; Elapsed = 20000 }
    ) {
        InModuleScope PurviewInternals -Parameters @{
            Profile = (Join-Path $TestDrive 'private-startup'); Cancel = $Cancel; ErrorId = $ErrorId; Elapsed = $Elapsed
        } {
            param($Profile, $Cancel, $ErrorId, $Elapsed)
            $script:fixtureTime = 1000L
            $script:fixtureCancel = $Cancel
            $script:fixtureProfile = (New-Item -Path $Profile -ItemType Directory).FullName
            $script:fixtureLauncher = Start-PurviewBrowserProcess -BrowserPath '/bin/sleep' -ArgumentList '60'
            $observer = [System.Diagnostics.Process]::GetProcessById($script:fixtureLauncher.Id)
            try {
                Mock Resolve-PurviewBrowserPath { '/bin/sleep' }
                Mock New-PurviewBrowserTemporaryProfile { $script:fixtureProfile }
                Mock Get-PurviewUnusedTcpPort { 9222 }
                Mock Start-PurviewBrowserProcess { $script:fixtureLauncher }
                Mock Get-PurviewBrowserMonotonicMilliseconds { $script:fixtureTime }
                Mock Start-Sleep { $script:fixtureTime += $Milliseconds }
                Mock Invoke-PurviewBrowserCdpRead {
                    if ($script:fixtureCancel) { throw [OperationCanceledException]::new('startup-canary') }
                    throw [System.Net.Sockets.SocketException]::new([int][System.Net.Sockets.SocketError]::ConnectionRefused)
                }
                Mock Invoke-PurviewBrowserDevToolsCommand { throw 'Unexpected DevTools command.' }
                Mock Connect-PurviewAuthArtifactSet { throw 'Unexpected connection adoption.' }

                $observer.HasExited | Should -BeFalse
                $warnings = @()
                $failure = try {
                    Connect-PurviewPortal -PrivateSession -TimeoutSeconds 30 -SkipValidation -ErrorAction Stop -WarningAction SilentlyContinue -WarningVariable warnings
                }
                catch { $_ }

                $observer.HasExited | Should -BeTrue
                Test-Path -LiteralPath $Profile -PathType Container | Should -BeTrue
                @($warnings).Count | Should -Be 1
                $warnings[0].Message | Should -Match '^PurviewTemporaryProfileRetained:'
                $failure.FullyQualifiedErrorId | Should -BeLike "$ErrorId*"
                $failure.TargetObject.Stage | Should -Be 'DevToolsStartup'
                $failure.TargetObject.ElapsedMilliseconds | Should -Be $Elapsed
                $failure.Exception.Message | Should -Not -Match 'startup-canary'
                Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
                Should -Invoke Invoke-PurviewBrowserDevToolsCommand -Times 0 -Exactly
                Should -Invoke Connect-PurviewAuthArtifactSet -Times 0 -Exactly
            }
            finally {
                if (-not $observer.HasExited) {
                    $observer.Kill()
                    $null = $observer.WaitForExit(2000)
                }
                $observer.Dispose()
                $script:fixtureLauncher.Dispose()
                Remove-Item -LiteralPath $Profile -Recurse -Force
            }
        }
    }

    It 'retains the private profile after an exited launcher and a refused endpoint if a detached child is still alive' -Skip:(-not $IsLinux -or -not [IO.File]::Exists('/usr/bin/setsid')) {
        $launcherScript = Join-Path $TestDrive 'inert detached launcher.sh'
        $childIdPath = Join-Path $TestDrive 'inert-child.pid'
        Set-Content -LiteralPath $launcherScript -Value @'
#!/bin/sh
/usr/bin/setsid /bin/sh -c 'printf "%s\n" "$$" > "$1"; exec /bin/sleep 20' inert-child "$1" </dev/null >/dev/null 2>&1 &
'@

        InModuleScope PurviewInternals -Parameters @{ LauncherScript = $launcherScript; ChildIdPath = $childIdPath } {
            param($LauncherScript, $ChildIdPath)

            $launcher = Start-PurviewBrowserProcess -BrowserPath '/bin/sh' -ArgumentList @($LauncherScript, $ChildIdPath)
            $child = $null
            try {
                $launcher.WaitForExit(5000) | Should -BeTrue
                for ($attempt = 0; $attempt -lt 50 -and -not (Test-Path -LiteralPath $ChildIdPath); $attempt++) {
                    Start-Sleep -Milliseconds 20
                }
                $child = [System.Diagnostics.Process]::GetProcessById([int](Get-Content -LiteralPath $ChildIdPath))
                $child.HasExited | Should -BeFalse
                $script:fixtureLauncher = $launcher

                Mock Resolve-PurviewBrowserPath { '/offline-fixture/browser' }
                Mock New-PurviewBrowserTemporaryProfile { '/offline-fixture/private-profile-canary' }
                Mock Get-PurviewUnusedTcpPort { 9222 }
                Mock Start-PurviewBrowserProcess { $script:fixtureLauncher }
                Mock Get-PurviewBrowserCdpVersion { @{ webSocketDebuggerUrl = 'ws://offline-fixture' } }
                Mock Invoke-PurviewBrowserCdpRead {
                    throw [System.Net.Sockets.SocketException]::new([int][System.Net.Sockets.SocketError]::ConnectionRefused)
                }
                Mock Invoke-PurviewBrowserDevToolsCommand {}
                Mock Stop-Process { throw 'Unexpected process stop.' }
                Mock Start-Sleep {}
                Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq '/offline-fixture/private-profile-canary' }
                Mock Remove-Item {}
                Mock Connect-PurviewAuthArtifactSet { throw 'Unexpected connection adoption.' }

                $cleanupWarnings = @()
                $failure = try {
                    $null = Connect-PurviewPortal -PrivateSession -SkipValidation -ErrorAction Stop -WarningAction SilentlyContinue -WarningVariable cleanupWarnings
                }
                catch { $_ }

                $failure.FullyQualifiedErrorId | Should -BeLike 'PurviewBrowserEndpointUnavailable*'
                @($cleanupWarnings).Count | Should -Be 1
                $cleanupWarnings[0].Message | Should -Match '^PurviewTemporaryProfileRetained:'
                $cleanupWarnings[0].Message | Should -Not -Match 'canary|offline-fixture|ws://'
                $child.HasExited | Should -BeFalse
                Should -Invoke Invoke-PurviewBrowserCdpRead -Times 1 -Exactly -ParameterFilter { $Path -eq 'list' }
                Should -Invoke Invoke-PurviewBrowserCdpRead -Times 0 -Exactly -ParameterFilter { $Path -eq 'version' }
                Should -Invoke Start-PurviewBrowserProcess -Times 1 -Exactly
                Should -Invoke Stop-Process -Times 0 -Exactly
                Should -Invoke Remove-Item -Times 0 -Exactly
            }
            finally {
                if ($child) {
                    try {
                        if (-not $child.HasExited) {
                            $child.Kill()
                            $null = $child.WaitForExit(2000)
                        }
                    }
                    finally { $child.Dispose() }
                }
                $launcher.Dispose()
            }
        }
    }

    It 'forces the launched process to stop when graceful shutdown fails' {
        InModuleScope PurviewInternals {
            $process = [pscustomobject]@{ Id = 100; HasExited = $false }
            Mock Invoke-PurviewBrowserDevToolsCommand { throw 'synthetic-close-failure' }
            Mock Wait-PurviewBrowserProcessExit { $false }
            Mock Stop-Process {}

            $messages = Stop-PurviewBrowserProcess -Process $process -BrowserWebSocketUrl 'ws://purview-browser' -CloseTimeoutMilliseconds 750 -Verbose 4>&1

            ($messages -join ' ') | Should -Match 'Graceful browser shutdown did not complete'
            ($messages -join ' ') | Should -Not -Match 'synthetic-close-failure'
            Should -Invoke Invoke-PurviewBrowserDevToolsCommand -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Browser.close' -and $TimeoutMilliseconds -eq 750
            }
            Should -Invoke Stop-Process -Times 1 -Exactly -ParameterFilter { $Id -eq 100 -and $Force }
            Should -Invoke Wait-PurviewBrowserProcessExit -Times 1 -Exactly -ParameterFilter { $TimeoutMilliseconds -eq 1000 }
        }
    }

    It 'closes the browser through DevTools even when the starter process already exited' {
        InModuleScope PurviewInternals {
            $process = [pscustomobject]@{
                Id        = 100
                HasExited = $true
            }

            $null = $process | Add-Member -MemberType ScriptMethod -Name Refresh -Value { } -PassThru
            Mock Invoke-PurviewBrowserDevToolsCommand { } -Verifiable -ParameterFilter {
                $WebSocketUrl -eq 'ws://purview-browser' -and
                $Method -eq 'Browser.close'
            }

            Stop-PurviewBrowserProcess -Process $process -BrowserWebSocketUrl 'ws://purview-browser'

            Should -InvokeVerifiable
        }
    }
}
