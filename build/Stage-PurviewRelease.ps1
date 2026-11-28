#Requires -Version 7.6
[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9a-f]{40}$')]
    [string] $Commit,

    [Parameter(Mandatory)]
    [string] $Destination,

    [switch] $VerifyOnly
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$repository = Split-Path -Parent $PSScriptRoot
$Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
$metadata = 'purview-surface-registry.json', 'purview-spec-candidates.json'
$metadataSources = @($metadata | ForEach-Object { "build/metadata/$_" })
$metadataTargets = @($metadata | ForEach-Object { "PurviewInternals/metadata/$_" })

if ((git -C $repository rev-parse HEAD) -cne $Commit) {
    throw 'Checkout differs from the release commit.'
}

if (-not $VerifyOnly) {
    $archive = Join-Path ([IO.Path]::GetTempPath()) ("purview-" + [guid]::NewGuid() + ".zip")
    $null = New-Item -Path $Destination -ItemType Directory
    try {
        git -C $repository archive --format=zip --output=$archive $Commit -- PurviewInternals/ @metadataSources
        Expand-Archive -LiteralPath $archive -DestinationPath $Destination
        Move-Item -LiteralPath (Join-Path $Destination 'build/metadata') -Destination (Join-Path $Destination 'PurviewInternals/metadata')
        Remove-Item -LiteralPath (Join-Path $Destination 'build')
    }
    finally {
        if (Test-Path -LiteralPath $archive) {
            Remove-Item -LiteralPath $archive
        }
    }
}

$expected = @(git -C $repository ls-tree -r --name-only $Commit -- PurviewInternals/) + $metadataTargets
$actual = @(Get-ChildItem -LiteralPath $Destination -Recurse -File -Force |
    ForEach-Object { [IO.Path]::GetRelativePath($Destination, $_.FullName).Replace('\', '/') })
if (Compare-Object -ReferenceObject $expected -DifferenceObject $actual -CaseSensitive) {
    throw 'Staged artifact files differ from the release inventory.'
}

for ($index = 0; $index -lt $metadata.Count; $index++) {
    $source = $metadataSources[$index]
    $target = Join-Path $Destination $metadataTargets[$index]
    $expectedBlob = git -C $repository rev-parse "${Commit}:$source"
    $actualBlob = git -C $repository hash-object --no-filters -- $target
    if ($actualBlob -cne $expectedBlob) {
        throw "Staged metadata $($metadata[$index]) differs from the release commit."
    }
}
