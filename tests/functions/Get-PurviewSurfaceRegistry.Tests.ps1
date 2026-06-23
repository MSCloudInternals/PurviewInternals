Describe 'Get-PurviewSurfaceRegistryData' {
    It 'reloads the registry when the backing file changes' {
        InModuleScope PurviewInternals {
            $tempPath = Join-Path ([System.IO.Path]::GetTempPath()) ("purview-surface-registry-{0}.json" -f [guid]::NewGuid())
            try {
                Set-Content -LiteralPath $tempPath -Value '{"routes":[{"name":"FirstRoute"}]}' -Encoding utf8NoBOM
                $firstWriteTime = [datetime]::UtcNow.AddMinutes(-2)
                (Get-Item -LiteralPath $tempPath).LastWriteTimeUtc = $firstWriteTime

                Mock Get-PurviewSurfaceRegistryPath { $tempPath }

                $script:purviewSurfaceRegistryCache = $null
                $script:purviewSurfaceRegistryCachePath = $null
                $script:purviewSurfaceRegistryCacheLastWriteTimeUtc = $null

                $first = Get-PurviewSurfaceRegistryData

                Set-Content -LiteralPath $tempPath -Value '{"routes":[{"name":"SecondRoute"}]}' -Encoding utf8NoBOM
                $secondWriteTime = [datetime]::UtcNow.AddMinutes(-1)
                (Get-Item -LiteralPath $tempPath).LastWriteTimeUtc = $secondWriteTime

                $second = Get-PurviewSurfaceRegistryData

                $first.routes[0].name | Should -Be 'FirstRoute'
                $second.routes[0].name | Should -Be 'SecondRoute'
            }
            finally {
                Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
                $script:purviewSurfaceRegistryCache = $null
                $script:purviewSurfaceRegistryCachePath = $null
                $script:purviewSurfaceRegistryCacheLastWriteTimeUtc = $null
            }
        }
    }
}
