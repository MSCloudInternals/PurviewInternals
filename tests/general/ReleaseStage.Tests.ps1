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
