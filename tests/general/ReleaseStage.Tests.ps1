Describe 'Purview release staging' {
    BeforeAll {
        $repository = Join-Path $PSScriptRoot '../..'
        $stager = Join-Path $repository 'build/Stage-PurviewRelease.ps1'
        $commit = git -C $repository rev-parse HEAD
        if ($LASTEXITCODE -ne 0) {
            throw 'Could not resolve the checked-out release commit.'
        }
        $stage = Join-Path $TestDrive 'release'
        & $stager -Commit $commit -Destination $stage
        $modulePath = Join-Path $stage 'PurviewInternals'
    }

    It 'runs discovery from the extracted module in a clean process outside the checkout' {
        $pwsh = (Get-Process -Id $PID).Path
        $smoke = Join-Path $repository 'build/Test-PurviewReleaseImport.ps1'
        & $pwsh -NoProfile -NonInteractive -File $smoke -ModulePath $modulePath
        $LASTEXITCODE | Should -Be 0
    }

    It 'packages the license from the pinned commit and detects later changes' {
        $path = Join-Path $modulePath 'LICENSE.txt'
        (git -C $repository hash-object --no-filters -- $path) | Should -BeExactly (git -C $repository rev-parse "${commit}:LICENSE")
        $original = [IO.File]::ReadAllBytes($path)
        try {
            Add-Content -LiteralPath $path -Value 'changed'
            { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*LICENSE.txt differs*'
        }
        finally {
            [IO.File]::WriteAllBytes($path, $original)
        }
    }

    It 'imports from a literal path containing brackets' {
        $copy = Join-Path $TestDrive 'modules[1]'
        Copy-Item -LiteralPath $stage -Destination $copy -Recurse
        $smoke = Join-Path $repository 'build/Test-PurviewReleaseImport.ps1'
        & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $smoke -ModulePath (Join-Path $copy 'PurviewInternals')
        $LASTEXITCODE | Should -Be 0
    }

    It 'builds a package only from the verified stage and refuses to overwrite it' {
        $builder = Join-Path $repository 'build/New-PurviewReleasePackage.ps1'
        $destination = Join-Path $TestDrive 'packages'
        { & $builder -Commit $commit -Stage $stage -Destination $modulePath } |
            Should -Throw '*outside the release stage*'
        $package = & $builder -Commit $commit -Stage $stage -Destination $destination
        $version = (Import-PowerShellDataFile -LiteralPath (Join-Path $modulePath 'PurviewInternals.psd1')).ModuleVersion
        $package.Name | Should -BeExactly "PurviewInternals.$version.nupkg"
        $hash = (Get-FileHash -LiteralPath $package.FullName).Hash
        { & $builder -Commit $commit -Stage $stage -Destination $destination } |
            Should -Throw '*already exists*'
        (Get-FileHash -LiteralPath $package.FullName).Hash | Should -BeExactly $hash

        $copy = Join-Path $TestDrive 'incomplete'
        Copy-Item -LiteralPath $stage -Destination $copy -Recurse
        Remove-Item -LiteralPath (Join-Path $copy 'PurviewInternals/metadata/purview-surface-registry.json')
        { & $builder -Commit $commit -Stage $copy -Destination $destination } |
            Should -Throw '*differ from the release inventory*'
    }

    It 'rejects package output through a linked directory before touching the stage' {
        $builder = Join-Path $repository 'build/New-PurviewReleasePackage.ps1'
        $kind = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
        $link = New-Item -ItemType $kind -Path (Join-Path $TestDrive 'redirect') -Target $modulePath
        try {
            foreach ($destination in $link.FullName, (Join-Path $link.FullName 'packages')) {
                { & $builder -Commit $commit -Stage $stage -Destination $destination } |
                    Should -Throw '*without linked ancestors*'
                & $stager -Commit $commit -Destination $stage -VerifyOnly
            }
            Test-Path -LiteralPath (Join-Path $modulePath 'packages') | Should -BeFalse
        }
        finally { $link.Delete() }
    }

    It 'unregisters the temporary feed and removes work files on restore failure' {
        $builder = Join-Path $repository 'build/New-PurviewReleasePackage.ps1'
        $destination = Join-Path $TestDrive 'failed-restore'
        $before = @(Get-PSResourceRepository | ForEach-Object Name)
        # Leave the registered local feed empty to exercise the real child process.
        Mock Compress-PSResource { }
        { & $builder -Commit $commit -Stage $stage -Destination $destination } |
            Should -Throw '*Restoring the local release package failed (pwsh exit *PurviewInternals*'
        @(Get-PSResourceRepository | ForEach-Object Name) | Should -Be $before
        @(Get-ChildItem -LiteralPath $destination -Force).Count | Should -Be 0
    }

    It 'rejects changed staged bytes for <file>' -ForEach @(
        @{ file = 'purview-surface-registry.json' }
        @{ file = 'purview-spec-candidates.json' }
    ) {
        $path = Join-Path $modulePath "metadata/$file"
        $original = [IO.File]::ReadAllBytes($path)
        try {
            Add-Content -LiteralPath $path -Value ' '
            { & $stager -Commit $commit -Destination $stage -VerifyOnly } |
                Should -Throw "*Staged metadata $file differs from the release commit*"
        }
        finally {
            [IO.File]::WriteAllBytes($path, $original)
        }
    }
}

Describe 'Purview release stage publication' {
    BeforeEach {
        $stager = Join-Path $PSScriptRoot '../../build/Stage-PurviewRelease.ps1'
        $commit = git -C (Split-Path $stager -Parent) rev-parse HEAD
        $parent = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $destination = Join-Path $parent 'release'
    }

    It 'refuses an existing destination and preserves its contents' {
        $null = New-Item -Path $destination -ItemType Directory -Force
        $sentinel = Join-Path $destination 'sentinel'
        Set-Content -LiteralPath $sentinel -Value 'existing'
        { & $stager -Commit $commit -Destination $destination } | Should -Throw '*destination already exists*'
        Get-Content -LiteralPath $sentinel | Should -BeExactly 'existing'
        @(Get-ChildItem -LiteralPath $parent -Force).Count | Should -Be 1
    }

    It 'cleans up an extraction failure without exposing a partial release' {
        Mock Expand-Archive {
            Test-Path -LiteralPath $destination | Should -BeFalse
            Test-Path -LiteralPath $LiteralPath | Should -BeTrue
            $null = New-Item -Path $DestinationPath -ItemType Directory
            throw 'Simulated extraction failure'
        }
        { & $stager -Commit $commit -Destination $destination } | Should -Throw '*Simulated extraction failure*'
        @(Get-ChildItem -LiteralPath $parent -Force).Count | Should -Be 0
    }

    Context 'when temporary directory cleanup fails' {
        BeforeEach {
            $WarningPreference = 'Stop'
            Mock Remove-Item {
                throw [IO.IOException]::new('Simulated cleanup failure')
            } -ParameterFilter { $LiteralPath -like (Join-Path $parent '.purview-stage-*') }
        }

        It 'warns with the temporary path and leaves a verifiable release' {
            $warnings = @(& $stager -Commit $commit -Destination $destination 3>&1)
            $work = Get-ChildItem -LiteralPath $parent -Directory -Force -Filter '.purview-stage-*'
            $warnings.Count | Should -Be 1
            $warnings[0] | Should -BeOfType ([Management.Automation.WarningRecord])
            $warnings[0].Message | Should -BeExactly "Could not remove release staging directory '$($work.FullName)': Simulated cleanup failure"
            # Verify in a clean process so the simulated cleanup failure stays local.
            & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $stager -Commit $commit -Destination $destination -VerifyOnly
            $LASTEXITCODE | Should -Be 0
        }

        It 'preserves the original staging failure' {
            Mock Expand-Archive { throw 'Simulated extraction failure' }
            { & $stager -Commit $commit -Destination $destination 3>$null } |
                Should -Throw '*Simulated extraction failure*'
            Test-Path -LiteralPath $destination | Should -BeFalse
        }
    }

    It 'validates the extracted bytes before publishing the candidate' {
        Mock Expand-Archive {
            [IO.Compression.ZipFile]::ExtractToDirectory($LiteralPath, $DestinationPath)
            Add-Content -LiteralPath (Join-Path $DestinationPath 'PurviewInternals/PurviewInternals.psd1') -Value '# Changed'
        }
        { & $stager -Commit $commit -Destination $destination } | Should -Throw '*PurviewInternals.psd1 differs from the release commit*'
        @(Get-ChildItem -LiteralPath $parent -Force).Count | Should -Be 0
    }

    It 'rejects altered function input before consolidation' {
        Mock Expand-Archive {
            [IO.Compression.ZipFile]::ExtractToDirectory($LiteralPath, $DestinationPath)
            Add-Content -LiteralPath (Join-Path $DestinationPath 'PurviewInternals/functions/Get-PurviewDiscoveryRoute.ps1') -Value '# Changed'
        }
        { & $stager -Commit $commit -Destination $destination } | Should -Throw '*Get-PurviewDiscoveryRoute.ps1 differs*'
        Test-Path -LiteralPath $destination | Should -BeFalse
    }

    It 'preserves a destination created during staging' {
        Mock Expand-Archive {
            [IO.Compression.ZipFile]::ExtractToDirectory($LiteralPath, $DestinationPath)
            $null = New-Item -Path $destination -ItemType Directory
        }
        { & $stager -Commit $commit -Destination $destination } | Should -Throw
        @(Get-ChildItem -LiteralPath $parent -Force).FullName | Should -BeExactly $destination
        @(Get-ChildItem -LiteralPath $destination -Force).Count | Should -Be 0
    }
}

Describe 'Purview release payload binding' {
    BeforeAll {
        $PSNativeCommandUseErrorActionPreference = $true
        $repo = Join-Path $PSScriptRoot '../..'
        $stager = Join-Path $repo 'build/Stage-PurviewRelease.ps1'
        $commit = git -C $repo rev-parse HEAD
        $reference = Join-Path $TestDrive 'reference'
        & $stager -Commit $commit -Destination $reference
        $scriptBytes = [IO.File]::ReadAllBytes("$reference/PurviewInternals/PurviewInternals.psm1")
        $scriptTrailer = "`r`n# SIG # Begin signature block`r`n# Zml4dHVyZQ==`r`n# SIG # End signature block`r`n"
        $xmlTrailer = "`r`n<!-- SIG # Begin signature block -->`r`n<!-- Zml4dHVyZQ== -->`r`n<!-- SIG # End signature block -->`r`n"
    }

    BeforeEach {
        $stage = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        Copy-Item -LiteralPath $reference -Destination $stage -Recurse
    }

    It 'reproduces the six-file release with no development loader or loose scripts' {
        $second = Join-Path $TestDrive 'second'
        & $stager -Commit $commit -Destination $second
        $root = Join-Path $second 'PurviewInternals'
        $files = Get-ChildItem -LiteralPath $root -File -Recurse -Force
        $files.Count | Should -Be 6
        foreach ($file in $files) {
            $relative = [IO.Path]::GetRelativePath($second, $file.FullName)
            (Get-FileHash -LiteralPath $file.FullName).Hash |
                Should -BeExactly (Get-FileHash -LiteralPath (Join-Path $reference $relative)).Hash
        }
        $text = [IO.File]::ReadAllText("$root/PurviewInternals.psm1")
        $text.Contains('. $file.FullName') | Should -BeFalse
        $text.Contains('function Get-PurviewDiscoveryRoute') | Should -BeTrue
        $text.Contains("`r") | Should -BeFalse
    }

    It 'ignores valid sibling metadata when the package lacks <artifact>' -ForEach @(
        @{ artifact = 'purview-surface-registry.json'; reader = 'Get-PurviewDiscoveryRoute'; errorPattern = '*surface registry was not found*' }
        @{ artifact = 'purview-spec-candidates.json'; reader = 'Get-PurviewNodocSpecCandidate'; errorPattern = '*spec candidate artifact was not found*' }
    ) {
        $module = Join-Path $stage 'PurviewInternals'
        $packaged = Join-Path $module "metadata/$artifact"
        $sibling = Join-Path $stage 'build/metadata'
        $null = [IO.Directory]::CreateDirectory($sibling)
        Move-Item -LiteralPath $packaged -Destination $sibling

        # Exercise the same sibling file with the unmodified development loader.
        $archive = Join-Path $stage 'source.zip'
        git -C $repo archive --format=zip --output=$archive $commit -- PurviewInternals/
        $development = Join-Path $stage 'development'
        [IO.Compression.ZipFile]::ExtractToDirectory($archive, $development)
        Move-Item -LiteralPath (Join-Path $development 'PurviewInternals') -Destination (Join-Path $stage 'source')
        $probe = {
            param($directory, $artifact, $reader)
            $ErrorActionPreference = 'Stop'
            $loaded = Import-Module (Join-Path $directory 'PurviewInternals.psd1') -PassThru
            & $loaded { param($name) Get-PurviewReleaseMetadataPath -Name $name } $artifact
            try {
                if (@(& $reader).Count) { 'loaded' }
            }
            catch { $_.Exception.Message }
        }
        $pwsh = (Get-Process -Id $PID).Path
        $sourceResult = & $pwsh -NoProfile -NonInteractive -CommandWithArgs ($probe.ToString()) (Join-Path $stage 'source') $artifact $reader
        $sourceResult[0] | Should -BeExactly (Join-Path $sibling $artifact)
        $sourceResult[1] | Should -BeExactly 'loaded'
        $releaseResult = & $pwsh -NoProfile -NonInteractive -CommandWithArgs ($probe.ToString()) $module $artifact $reader
        $releaseResult[0] | Should -BeExactly $packaged
        $releaseResult[1] | Should -BeLike $errorPattern
    }

    It 'rejects a reintroduced development directory even when empty' {
        $null = New-Item -ItemType Directory -Path "$stage/PurviewInternals/functions"
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*differ from the release inventory*'
    }

    It 'regenerates from checked Git inputs during independent verification' {
        Mock Expand-Archive {
            [IO.Compression.ZipFile]::ExtractToDirectory($LiteralPath, $DestinationPath)
            Add-Content -LiteralPath (Join-Path $DestinationPath 'PurviewInternals/PurviewInternals.psm1') -Value '# Changed'
        }
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } |
            Should -Throw '*Module input PurviewInternals/PurviewInternals.psm1 differs*'
    }

    It 'rejects substitution of the development loader for the generated module' {
        git -C $repo cat-file blob "${commit}:PurviewInternals/PurviewInternals.psm1" > "$stage/PurviewInternals/PurviewInternals.psm1"
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*PurviewInternals.psm1 differs*'
    }

    It 'accepts byte-identical unsigned files and the two observed trailer layouts' {
        & $stager -Commit $commit -Destination $stage -VerifyOnly
        [IO.File]::AppendAllText("$stage/PurviewInternals/PurviewInternals.psm1", $scriptTrailer)
        [IO.File]::AppendAllText("$stage/PurviewInternals/PurviewInternals.Format.ps1xml", $xmlTrailer)
        & $stager -Commit $commit -Destination $stage -VerifyOnly
    }

    It 'rejects a changed signed payload even when a trailer has the expected layout' {
        $file = "$stage/PurviewInternals/PurviewInternals.psm1"
        [IO.File]::WriteAllBytes($file, $scriptBytes + [Text.Encoding]::ASCII.GetBytes(" $scriptTrailer"))
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*PurviewInternals.psm1 differs from the release commit*'
    }

    It 'rejects bytes after the terminal trailer' {
        [IO.File]::AppendAllText("$stage/PurviewInternals/PurviewInternals.psm1", $scriptTrailer + 'extra')
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*PurviewInternals.psm1 differs from the release commit*'
    }

    It 'requires exact bytes for unsigned artifact files' {
        [IO.File]::AppendAllText("$stage/PurviewInternals/LICENSE.txt", $scriptTrailer)
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*LICENSE.txt differs from the release commit*'
    }

    It 'rejects an unexpected file in the release inventory' {
        Set-Content -LiteralPath "$stage/PurviewInternals/Unexpected.txt" -Value 'Unexpected'
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*differ from the release inventory*'
    }
}
