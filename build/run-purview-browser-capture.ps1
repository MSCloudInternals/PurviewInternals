param(
    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$PlanIds,

    [Parameter()]
    [string]$TenantId,

    [Parameter()]
    [string]$ClientVersion = '1.0.2774.1',

    [Parameter()]
    [string]$StorageStatePath,

    [Parameter()]
    [string]$MetadataPath,

    [Parameter()]
    [string]$SccAuth,

    [Parameter()]
    [string]$CookieJarPath,

    [Parameter()]
    [string]$BrowserUserDataDir,

    [Parameter()]
    [string]$BrowserProfileDirectory = 'Default',

    [Parameter()]
    [string]$OutputPath,

    [Parameter()]
    [ValidateSet('msedge', 'chrome')]
    [string]$BrowserChannel = 'msedge',

    [Parameter()]
    [switch]$Headed,

    [Parameter()]
    [switch]$ExecuteMutationFlows,

    [Parameter()]
    [string]$ArtifactRoot = (Join-Path (Join-Path $PSScriptRoot '..\TestResults') 'Artifacts'),

    [Parameter()]
    [string]$RuntimeRoot = (Join-Path ([System.IO.Path]::GetTempPath()) 'PurviewInternals-PlaywrightCaptureRuntime')
)

function Initialize-PurviewPlaywrightCaptureRuntime {
    param(
        [Parameter(Mandatory)]
        [string]$RuntimeRoot
    )

    $playwrightModulePath = Join-Path $RuntimeRoot 'node_modules\playwright'
    if (-not (Test-Path -LiteralPath $playwrightModulePath)) {
        $null = New-Item -Path $RuntimeRoot -ItemType Directory -Force
        npm install --prefix $RuntimeRoot --no-package-lock --no-save playwright
        if ($LASTEXITCODE -ne 0) {
            throw 'Failed to install playwright for browser capture.'
        }
    }

    return [pscustomobject]@{
        NodeModulesPath = Join-Path $RuntimeRoot 'node_modules'
    }
}

$repoRoot = [string](Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..'))
. (Join-Path $PSScriptRoot 'PurviewSurfaceRegistry.ps1')
$PlanIds = ConvertTo-PurviewCapturePlanIds -PlanIds $PlanIds
if ($null -ne $PlanIds -and $PlanIds.Count -gt 0) {
    $registry = Get-PurviewSurfaceRegistry -RepositoryRoot $repoRoot
    $null = Get-PurviewSurfacePlanRecords -Registry $registry -PlanIds $PlanIds
}

$resolvedArtifactRoot = if ([System.IO.Path]::IsPathRooted($ArtifactRoot)) {
    $ArtifactRoot
}
else {
    Join-Path $repoRoot $ArtifactRoot
}

$resolvedOutputPath = if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    Join-Path $resolvedArtifactRoot 'purview-browser-captures.json'
}
else {
    if ([System.IO.Path]::IsPathRooted($OutputPath)) {
        $OutputPath
    }
    else {
        Join-Path $repoRoot $OutputPath
    }
}

$resolvedStorageStatePath = if ([string]::IsNullOrWhiteSpace($StorageStatePath)) {
    $null
}
elseif ([System.IO.Path]::IsPathRooted($StorageStatePath)) {
    $StorageStatePath
}
else {
    Join-Path $repoRoot $StorageStatePath
}
$resolvedBrowserUserDataDir = if ([string]::IsNullOrWhiteSpace($BrowserUserDataDir)) {
    $null
}
elseif ([System.IO.Path]::IsPathRooted($BrowserUserDataDir)) {
    $BrowserUserDataDir
}
else {
    Join-Path $repoRoot $BrowserUserDataDir
}
$resolvedMetadataPath = if ([string]::IsNullOrWhiteSpace($MetadataPath)) {
    $null
}
elseif ([System.IO.Path]::IsPathRooted($MetadataPath)) {
    $MetadataPath
}
else {
    Join-Path $repoRoot $MetadataPath
}
$discoveryPlanPath = Join-Path $resolvedArtifactRoot 'purview-discovery-plan.json'
$capturePlanPath = Join-Path $resolvedArtifactRoot 'purview-browser-capture-plan.json'
$specPath = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\tests\playwright\purview-browser-capture.spec.js')
$configPath = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'playwright.discovery.config.js')
$specCliPath = 'purview-browser-capture\.spec\.js$'
$configCliPath = 'build/playwright.discovery.config.js'

$null = New-Item -Path $resolvedArtifactRoot -ItemType Directory -Force

if ([string]::IsNullOrWhiteSpace($resolvedStorageStatePath)) {
    if ([string]::IsNullOrWhiteSpace($resolvedBrowserUserDataDir) -and [string]::IsNullOrWhiteSpace($SccAuth) -and [string]::IsNullOrWhiteSpace($CookieJarPath)) {
        throw 'Provide -StorageStatePath, -BrowserUserDataDir, -SccAuth, or -CookieJarPath so Playwright can run with an authenticated Purview portal session.'
    }

    if ([string]::IsNullOrWhiteSpace($resolvedBrowserUserDataDir)) {
        $resolvedStorageStatePath = Join-Path $resolvedArtifactRoot 'purview-playwright-storage-state.json'
        $resolvedMetadataPath = Join-Path $resolvedArtifactRoot 'purview-playwright-metadata.json'
        $storageStateSplat = @{
            OutputPath    = $resolvedStorageStatePath
            MetadataPath  = $resolvedMetadataPath
            TenantId      = $TenantId
            ClientVersion = $ClientVersion
        }
        if (-not [string]::IsNullOrWhiteSpace($CookieJarPath)) {
            $storageStateSplat.CookieJarPath = $CookieJarPath
        }
        else {
            $storageStateSplat.SccAuth = $SccAuth
        }

        & (Join-Path $PSScriptRoot 'export-purview-playwright-storage-state.ps1') @storageStateSplat | Out-Null
    }
}

& (Join-Path $PSScriptRoot 'export-purview-discovery-plan.ps1') -PlanIds $PlanIds -TenantId $TenantId -ClientVersion $ClientVersion -DiscoveryPlanPath $discoveryPlanPath -CapturePlanPath $capturePlanPath | Out-Null

$captureEnvironment = @{
    NODE_PATH                         = $null
    PURVIEW_PLAYWRIGHT_STORAGE        = $resolvedStorageStatePath
    PURVIEW_PLAYWRIGHT_METADATA       = $resolvedMetadataPath
    PURVIEW_DISCOVERY_PLAN            = $discoveryPlanPath
    PURVIEW_CAPTURE_PLAN              = $capturePlanPath
    PURVIEW_CAPTURE_OUTPUT            = $resolvedOutputPath
    PURVIEW_BROWSER_CHANNEL           = $BrowserChannel
    PURVIEW_BROWSER_HEADED            = if ($Headed) { '1' } else { '0' }
    PURVIEW_CAPTURE_INCLUDE_MUTATIONS = if ($ExecuteMutationFlows) { '1' } else { '0' }
    PURVIEW_BROWSER_USER_DATA_DIR      = $resolvedBrowserUserDataDir
    PURVIEW_BROWSER_PROFILE_DIRECTORY = $null
}

$previousEnvironment = @{}
foreach ($name in $captureEnvironment.Keys) {
    $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
}

if ($resolvedBrowserUserDataDir) {
    $captureEnvironment.PURVIEW_BROWSER_PROFILE_DIRECTORY = $BrowserProfileDirectory
}
elseif ([string]::IsNullOrWhiteSpace($StorageStatePath)) {
    # Keep the existing profile fallback for storage state generated from cookie inputs.
    $captureEnvironment.PURVIEW_BROWSER_USER_DATA_DIR = $previousEnvironment.PURVIEW_BROWSER_USER_DATA_DIR
    $captureEnvironment.PURVIEW_BROWSER_PROFILE_DIRECTORY = $previousEnvironment.PURVIEW_BROWSER_PROFILE_DIRECTORY
}

try {
    $runtime = Initialize-PurviewPlaywrightCaptureRuntime -RuntimeRoot $RuntimeRoot
    $captureEnvironment.NODE_PATH = if ([string]::IsNullOrWhiteSpace($previousEnvironment.NODE_PATH)) {
        $runtime.NodeModulesPath
    }
    else {
        "$($runtime.NodeModulesPath);$($previousEnvironment.NODE_PATH)"
    }

    foreach ($name in $captureEnvironment.Keys) {
        Set-Item -LiteralPath "Env:$name" -Value $captureEnvironment[$name]
    }

    Push-Location -LiteralPath $repoRoot
    try {
        npx --prefix $RuntimeRoot playwright test $specCliPath --config $configCliPath --workers 1
        if ($LASTEXITCODE -ne 0) {
            throw "Purview browser capture failed with exit code $LASTEXITCODE."
        }
    }
    finally {
        Pop-Location
    }

    [pscustomobject]@{
        OutputPath       = $resolvedOutputPath
        DiscoveryPlanPath = $discoveryPlanPath
        CapturePlanPath  = $capturePlanPath
        StorageStatePath = $resolvedStorageStatePath
        SpecPath         = [string]$specPath
        ConfigPath       = [string]$configPath
        ExecuteMutationFlows = [bool]$ExecuteMutationFlows
        BrowserChannel   = $BrowserChannel
        BrowserUserDataDir = $resolvedBrowserUserDataDir
        BrowserProfileDirectory = $BrowserProfileDirectory
    }
}
finally {
    foreach ($name in $previousEnvironment.Keys) {
        Set-Item -LiteralPath "Env:$name" -Value $previousEnvironment[$name]
    }
}
