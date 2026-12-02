Describe 'Purview capture plan CLI' {
    BeforeAll {
        $pwsh = (Get-Process -Id $PID).Path
        $exporter = Join-Path $PSScriptRoot '../../build/export-purview-discovery-plan.ps1'
        $wrapper = Join-Path $PSScriptRoot '../../build/run-purview-browser-capture.ps1'
    }

    BeforeEach {
        $artifactId = New-Guid
        $discoveryPath = Join-Path $TestDrive "discovery-$artifactId.json"
        $capturePath = Join-Path $TestDrive "capture-$artifactId.json"
    }

    It 'exports plans for two comma-separated IDs passed to pwsh -File' {
        $null = & $pwsh -NoProfile -File $exporter -PlanIds 'portal-bootstrap,audit-search' -DiscoveryPlanPath $discoveryPath -CapturePlanPath $capturePath

        $LASTEXITCODE | Should -Be 0
        $discovery = Get-Content -LiteralPath $discoveryPath -Raw | ConvertFrom-Json
        $capture = Get-Content -LiteralPath $capturePath -Raw | ConvertFrom-Json
        $discovery.PlanIds | Should -Be @('portal-bootstrap', 'audit-search')
        $capture.PlanIds | Should -Be @('portal-bootstrap', 'audit-search')
        $discovery.Routes.Name | Should -Contain 'PortalBootstrap'
        $discovery.Routes.Route | Should -Contain '/audit/auditsearch'
    }

    It 'rejects <Selection> before writing either artifact' -TestCases @(
        @{ Selection = 'unknown-one'; UnknownIds = @('unknown-one') }
        @{ Selection = 'portal-bootstrap,unknown-one,unknown-two'; UnknownIds = @('unknown-one', 'unknown-two') }
    ) {
        param($Selection, $UnknownIds)

        $output = & $pwsh -NoProfile -File $exporter -PlanIds $Selection -DiscoveryPlanPath $discoveryPath -CapturePlanPath $capturePath 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        $output -join ' ' | Should -Match 'Unknown Purview plan ID'
        foreach ($id in $UnknownIds) {
            $output -join ' ' | Should -Match ([regex]::Escape($id))
        }
        Test-Path -LiteralPath $discoveryPath | Should -BeFalse
        Test-Path -LiteralPath $capturePath | Should -BeFalse
    }

    It 'rejects an unknown ID in a PowerShell array' {
        {
            & $exporter -PlanIds @('portal-bootstrap', 'unknown-one') -DiscoveryPlanPath $discoveryPath -CapturePlanPath $capturePath
        } | Should -Throw '*Unknown Purview plan ID*unknown-one*'
        Test-Path -LiteralPath $discoveryPath | Should -BeFalse
        Test-Path -LiteralPath $capturePath | Should -BeFalse
    }

    It 'rejects an unknown wrapper CLI ID before requiring auth or creating the artifact directory' {
        $artifactRoot = Join-Path $TestDrive "artifacts-$artifactId"
        $runtimeRoot = Join-Path $TestDrive "runtime-$artifactId"
        $output = & $pwsh -NoProfile -File $wrapper -PlanIds unknown-one -ArtifactRoot $artifactRoot -RuntimeRoot $runtimeRoot 2>&1

        $LASTEXITCODE | Should -Not -Be 0
        $output -join ' ' | Should -Match 'Unknown Purview plan ID.*unknown-one'
        Test-Path -LiteralPath $artifactRoot | Should -BeFalse
        Test-Path -LiteralPath $runtimeRoot | Should -BeFalse
    }
}
