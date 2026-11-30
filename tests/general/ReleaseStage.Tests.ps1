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
        Push-Location -LiteralPath $stage
        try {
            $pwsh = (Get-Process -Id $PID).Path
            & $pwsh -NoProfile -NonInteractive -CommandWithArgs '
                $ErrorActionPreference = "Stop"
                $modulePath = $args[0]
                $module = Import-Module (Join-Path $modulePath "PurviewInternals.psd1") -PassThru
                $paths = & $module {
                    Get-PurviewSurfaceRegistryPath
                    Get-PurviewSpecCandidateArtifactPath
                }
                foreach ($path in $paths) {
                    if ([IO.Path]::GetDirectoryName($path) -cne (Join-Path $modulePath "metadata")) {
                        throw "Metadata resolved outside the packaged module: $path"
                    }
                }

                $route = Get-PurviewDiscoveryRoute -StableOnly | Where-Object {
                    $_.name -ceq "GetToken" -and $_.path -ceq "/api/Auth/getToken"
                }
                if (-not $route) {
                    throw "Expected the stable GetToken route in the packaged registry."
                }

                $candidate = Get-PurviewNodocSpecCandidate -Surface Portal | Where-Object {
                    $_.path -ceq "/api/Auth/getToken" -and
                        $_.operationId -ceq "PurviewPortal.Auth.GetToken" -and
                        $_.source -ceq "nodoc-purview-portal"
                }
                if (-not $candidate) {
                    throw "Expected the known GetToken fallback spec candidate."
                }
            ' $modulePath
            $LASTEXITCODE | Should -Be 0
        }
        finally {
            Pop-Location
        }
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
            & $stager -Commit $commit -Destination $destination -VerifyOnly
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
        $repo = Join-Path $TestDrive 'fixture'
        $build = Join-Path $repo 'build'
        $null = New-Item -Path "$build/metadata", "$repo/PurviewInternals" -ItemType Directory -Force
        $stager = Join-Path $build 'Stage-PurviewRelease.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../../build/Stage-PurviewRelease.ps1') -Destination $stager
        foreach ($name in 'purview-surface-registry.json', 'purview-spec-candidates.json') {
            Set-Content -LiteralPath "$build/metadata/$name" -Value '{}'
        }
        $encoding = [Text.UTF8Encoding]::new($true)
        $scriptBytes = $encoding.GetPreamble() + $encoding.GetBytes("# Fixture`n# Mixed endings`r`n# No final newline")
        [IO.File]::WriteAllBytes("$repo/PurviewInternals/Fixture.ps1", $scriptBytes)
        [IO.File]::WriteAllBytes("$repo/PurviewInternals/Fixture.ps1xml", [Text.Encoding]::UTF8.GetBytes("<Configuration />`n"))
        [IO.File]::WriteAllBytes("$repo/PurviewInternals/Fixture.txt", [byte[]](0, 128, 255, 10))
        git -C $repo init --quiet --object-format=sha1
        git -C $repo -c core.autocrlf=false add -- PurviewInternals build/metadata
        git -C $repo -c core.hooksPath=./no-hooks -c user.name='Offline test' -c user.email='offline@example.invalid' commit --quiet --no-gpg-sign -m Fixture
        $commit = git -C $repo rev-parse HEAD
        $scriptTrailer = "`r`n# SIG # Begin signature block`r`n# Zml4dHVyZQ==`r`n# SIG # End signature block`r`n"
        $xmlTrailer = "`r`n<!-- SIG # Begin signature block -->`r`n<!-- Zml4dHVyZQ== -->`r`n<!-- SIG # End signature block -->`r`n"
    }

    BeforeEach {
        $stage = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        & $stager -Commit $commit -Destination $stage
    }

    It 'accepts byte-identical unsigned files and the two observed trailer layouts' {
        & $stager -Commit $commit -Destination $stage -VerifyOnly
        [IO.File]::AppendAllText("$stage/PurviewInternals/Fixture.ps1", $scriptTrailer)
        [IO.File]::AppendAllText("$stage/PurviewInternals/Fixture.ps1xml", $xmlTrailer)
        & $stager -Commit $commit -Destination $stage -VerifyOnly
    }

    It 'rejects a changed signed payload even when a trailer has the expected layout' {
        $file = "$stage/PurviewInternals/Fixture.ps1"
        [IO.File]::WriteAllBytes($file, $scriptBytes + [Text.Encoding]::ASCII.GetBytes(" $scriptTrailer"))
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*Fixture.ps1 differs from the release commit*'
    }

    It 'rejects bytes after the terminal trailer' {
        [IO.File]::AppendAllText("$stage/PurviewInternals/Fixture.ps1", $scriptTrailer + 'extra')
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*Fixture.ps1 differs from the release commit*'
    }

    It 'requires exact bytes for unsigned artifact files' {
        [IO.File]::AppendAllText("$stage/PurviewInternals/Fixture.txt", $scriptTrailer)
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*Fixture.txt differs from the release commit*'
    }

    It 'rejects an unexpected file in the release inventory' {
        Set-Content -LiteralPath "$stage/PurviewInternals/Unexpected.txt" -Value 'Unexpected'
        { & $stager -Commit $commit -Destination $stage -VerifyOnly } | Should -Throw '*differ from the release inventory*'
    }
}
