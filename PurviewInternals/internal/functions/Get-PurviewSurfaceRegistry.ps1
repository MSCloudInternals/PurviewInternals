function Get-PurviewReleaseMetadataPath {
    param([string] $Name)

    $moduleRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $packagedPath = Join-Path $moduleRoot "metadata/$Name"
    if (Test-Path -LiteralPath $packagedPath -PathType Leaf) {
        return $packagedPath
    }

    $repositoryRoot = Split-Path -Parent $moduleRoot
    return Join-Path $repositoryRoot "build/metadata/$Name"
}

function Get-PurviewSurfaceRegistryPath {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return Get-PurviewReleaseMetadataPath -Name 'purview-surface-registry.json'
}

function Get-PurviewSpecCandidateArtifactPath {
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return Get-PurviewReleaseMetadataPath -Name 'purview-spec-candidates.json'
}

function Get-PurviewSurfaceRegistryData {
    [CmdletBinding()]
    param()

    $registryPath = Get-PurviewSurfaceRegistryPath
    if (-not (Test-Path -LiteralPath $registryPath)) {
        throw "Purview surface registry was not found at '$registryPath'."
    }

    $registryItem = Get-Item -LiteralPath $registryPath
    $registryLastWriteTimeUtc = $registryItem.LastWriteTimeUtc
    $shouldReload = (-not $script:purviewSurfaceRegistryCache) `
        -or ($script:purviewSurfaceRegistryCachePath -ne $registryPath) `
        -or (-not $script:purviewSurfaceRegistryCacheLastWriteTimeUtc) `
        -or ($script:purviewSurfaceRegistryCacheLastWriteTimeUtc -ne $registryLastWriteTimeUtc)

    if ($shouldReload) {
        $script:purviewSurfaceRegistryCache = (Get-Content -LiteralPath $registryPath -Raw).TrimStart([char]0xFEFF) | ConvertFrom-Json -Depth 100
        $script:purviewSurfaceRegistryCachePath = $registryPath
        $script:purviewSurfaceRegistryCacheLastWriteTimeUtc = $registryLastWriteTimeUtc
    }

    return $script:purviewSurfaceRegistryCache
}
