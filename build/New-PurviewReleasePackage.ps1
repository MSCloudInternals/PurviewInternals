#Requires -Version 7.6
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Commit,
    [Parameter(Mandatory)]
    [string] $Stage,
    [Parameter(Mandatory)]
    [string] $Destination
)

$ErrorActionPreference = 'Stop'
$Stage = (Resolve-Path -LiteralPath $Stage).ProviderPath
$Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
& "$PSScriptRoot/Stage-PurviewRelease.ps1" -Commit $Commit -Destination $Stage -VerifyOnly
# A directory link on either path could put the package inside the stage.
foreach ($path in $Stage, $Destination) {
    for ($dir = [IO.DirectoryInfo]::new($path); $null -ne $dir; $dir = $dir.Parent) {
        if ($dir.LinkTarget -or ($dir.Exists -and ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw 'Use release and package directories without linked ancestors.'
        }
    }
}
$relativeOutput = [IO.Path]::GetRelativePath($Stage, $Destination)
if (-not [IO.Path]::IsPathRooted($relativeOutput) -and
    $relativeOutput -ne '..' -and -not $relativeOutput.StartsWith('..' + [IO.Path]::DirectorySeparatorChar)) {
    throw 'Choose a package destination outside the release stage.'
}
$module = Join-Path $Stage 'PurviewInternals'
$version = (Import-PowerShellDataFile -LiteralPath (Join-Path $module 'PurviewInternals.psd1')).ModuleVersion
$target = Join-Path $Destination "PurviewInternals.$version.nupkg"
if (Test-Path -LiteralPath $target) { throw "Package already exists: $target" }

# Restore only from the local package, then compare every installed file with the stage.
# Keep the final no-overwrite rename on the same volume.
$null = [IO.Directory]::CreateDirectory($Destination)
$work = (New-Item -ItemType Directory -Path $Destination -Name ([guid]::NewGuid().ToString('N'))).FullName
$repository = "PurviewOffline$([guid]::NewGuid().ToString('N'))"
try {
    $feed = [IO.Directory]::CreateDirectory((Join-Path $work 'feed')).FullName
    $restore = [IO.Directory]::CreateDirectory((Join-Path $work 'restore')).FullName
    Compress-PSResource -Path $module -DestinationPath $feed
    Register-PSResourceRepository -Name $repository -Uri $feed -Trusted -ErrorAction Stop
    try {
        # A local PSResourceGet restore can leave the archive open on Windows.
        # Exit the reader process before attempting the no-overwrite rename.
        $restoreLog = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -CommandWithArgs ({
            param($version, $repository, $restore)
            Save-PSResource -Name PurviewInternals -Version $version -Repository $repository -Path $restore -Quiet -ErrorAction Stop
        }.ToString()) $version $repository $restore 2>&1
        if ($LASTEXITCODE -ne 0) {
            $exitCode = $LASTEXITCODE
            $detail = ($restoreLog | Select-Object -Last 8) -join [Environment]::NewLine
            throw "Restoring the local release package failed (pwsh exit $exitCode). $detail"
        }
    }
    finally { Unregister-PSResourceRepository -Name $repository }

    $installed = Join-Path $restore "PurviewInternals/$version"
    $expected = @(Get-ChildItem -LiteralPath $module -Recurse -File -Force)
    if (@(Get-ChildItem -LiteralPath $installed -Recurse -File -Force).Count -ne $expected.Count) {
        throw 'Restored package inventory differs from the release stage.'
    }
    foreach ($file in $expected) {
        $relative = [IO.Path]::GetRelativePath($module, $file.FullName)
        $copy = Join-Path $installed $relative
        if ((Get-FileHash -LiteralPath $file.FullName).Hash -cne (Get-FileHash -LiteralPath $copy).Hash) {
            throw "Restored package differs from the release stage: $relative"
        }
    }
    & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File "$PSScriptRoot/Test-PurviewReleaseImport.ps1" -ModulePath $installed
    if ($LASTEXITCODE -ne 0) { throw 'Restored package import failed.' }

    [IO.File]::Move((Join-Path $feed "PurviewInternals.$version.nupkg"), $target)
    Get-Item -LiteralPath $target
}
finally {
    try { Remove-Item -LiteralPath $work -Force -Recurse -ErrorAction Stop }
    catch { Write-Warning "Could not remove temporary packaging directory '$work'." -WarningAction Continue }
}
