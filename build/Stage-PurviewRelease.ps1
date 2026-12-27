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
$releaseFiles = [ordered]@{
    'LICENSE' = 'PurviewInternals/LICENSE.txt'
    'build/metadata/purview-surface-registry.json' = 'PurviewInternals/metadata/purview-surface-registry.json'
    'build/metadata/purview-spec-candidates.json' = 'PurviewInternals/metadata/purview-spec-candidates.json'
}

if ((git -C $repository rev-parse HEAD) -cne $Commit) {
    throw 'Checkout differs from the release commit.'
}

function Get-GitBlobId([byte[]] $Bytes, [int] $Length) {
    $hash = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA1)
    try {
        $header = 'blob ' + $Length.ToString([Globalization.CultureInfo]::InvariantCulture) + [char]0
        $hash.AppendData([Text.Encoding]::ASCII.GetBytes($header))
        $hash.AppendData($Bytes, 0, $Length)
        [Convert]::ToHexStringLower($hash.GetHashAndReset())
    }
    finally {
        $hash.Dispose()
    }
}

function Get-UnsignedPayloadLength([byte[]] $Bytes, [string] $Extension) {
    # The Windows SIP appends a CRLF-delimited trailer. Latin-1 lets us inspect
    # its ASCII markers without changing bytes or losing track of their offsets.
    switch ($Extension) {
        { $_ -in '.ps1', '.psm1', '.psd1' } { $prefix = '# '; $suffix = '' }
        '.ps1xml' { $prefix = '<!-- '; $suffix = ' -->' }
        default { return }
    }
    $body = [Text.Encoding]::Latin1.GetString($Bytes)
    $begin = "`r`n${prefix}SIG # Begin signature block${suffix}`r`n"
    $offset = $body.LastIndexOf($begin, [StringComparison]::Ordinal)
    if ($offset -lt 0) {
        return
    }
    $linePrefix = [regex]::Escape($prefix)
    $lineSuffix = [regex]::Escape($suffix) + '\r\n'
    $end = [regex]::Escape("${prefix}SIG # End signature block${suffix}`r`n")
    if ($body.Substring($offset + $begin.Length) -cmatch "\A(?:${linePrefix}[A-Za-z0-9+/]+={0,2}${lineSuffix})+$end\z") {
        $offset
    }
}

$expected = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
foreach ($entry in (git -C $repository ls-tree -r '--format=%(objectmode)%x09%(objectname)%x09%(path)' $Commit -- PurviewInternals/)) {
    $mode, $blob, $path = $entry -split '\t', 3
    if ($mode -notin '100644', '100755') {
        throw "Unsupported release inventory entry $path."
    }
    $expected.Add($path, $blob)
}
foreach ($source in $releaseFiles.Keys) {
    $expected.Add($releaseFiles[$source], (git -C $repository rev-parse "${Commit}:$source"))
}

function Assert-StagedRelease([string] $Root) {
    $rootItem = Get-Item -LiteralPath $Root -Force
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The release stage must be a directory without links.'
    }
    $items = @(Get-ChildItem -LiteralPath $Root -Recurse -Force)
    $files = @($items | Where-Object { -not $_.PSIsContainer })
    if (($items | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) -or
        (Compare-Object -ReferenceObject @($expected.Keys) -DifferenceObject @(
            $files | ForEach-Object { [IO.Path]::GetRelativePath($Root, $_.FullName).Replace([IO.Path]::DirectorySeparatorChar, '/') }
        ) -CaseSensitive)) {
        throw 'Staged artifact files differ from the release inventory.'
    }

    foreach ($file in $files) {
        $path = [IO.Path]::GetRelativePath($Root, $file.FullName).Replace([IO.Path]::DirectorySeparatorChar, '/')
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        $expectedBlob = $expected[$path]
        if ((Get-GitBlobId $bytes $bytes.Length) -ceq $expectedBlob) {
            continue
        }
        if ($VerifyOnly) {
            $length = Get-UnsignedPayloadLength $bytes $file.Extension
            if ($null -ne $length -and (Get-GitBlobId $bytes $length) -ceq $expectedBlob) {
                continue
            }
        }
        if ($path.StartsWith('PurviewInternals/metadata/', [StringComparison]::Ordinal)) {
            throw "Staged metadata $($file.Name) differs from the release commit."
        }
        throw "Staged artifact file $path differs from the release commit."
    }
}

if ($VerifyOnly) {
    Assert-StagedRelease $Destination
    return
}

$Destination = [IO.Path]::TrimEndingDirectorySeparator($Destination)
if (Test-Path -LiteralPath $Destination) {
    throw "Release destination already exists: $Destination"
}
$parent = [IO.Path]::GetDirectoryName($Destination)
$null = [IO.Directory]::CreateDirectory($parent)
$work = if ($IsWindows) {
    (New-Item -Path $parent -Name ('.purview-stage-' + [guid]::NewGuid()) -ItemType Directory).FullName
}
else {
    mktemp -d (Join-Path $parent '.purview-stage-XXXXXXXX')
}
try {
    $stage = Join-Path $work 'candidate'
    $archive = Join-Path $work 'module.zip'
    git -C $repository -c core.autocrlf=false archive --format=zip --output=$archive $Commit -- PurviewInternals/
    Expand-Archive -LiteralPath $archive -DestinationPath $stage
    $null = New-Item -Path (Join-Path $stage 'PurviewInternals/metadata') -ItemType Directory
    foreach ($source in $releaseFiles.Keys) {
        $target = Join-Path $stage $releaseFiles[$source]
        git -C $repository cat-file blob "${Commit}:$source" > $target
    }
    Assert-StagedRelease $stage

    if ($IsLinux) {
        # GNU mv requests a no-replace rename and never treats Destination as a parent.
        mv -nT -- $stage $Destination
        if ([IO.Directory]::Exists($stage)) {
            throw "Release destination already exists: $Destination"
        }
    }
    else {
        [IO.Directory]::Move($stage, $Destination)
    }
}
finally {
    try {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop
    }
    catch {
        Write-Warning "Could not remove release staging directory '$work': $($_.Exception.Message)" -WarningAction Continue
    }
}
