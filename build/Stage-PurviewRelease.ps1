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

$moduleAssets = 'PurviewInternals/PurviewInternals.psd1', 'PurviewInternals/PurviewInternals.Format.ps1xml'
$moduleFile = 'PurviewInternals/PurviewInternals.psm1'
$transport = 'PurviewInternals/internal/functions/PortalTransport.ps1'
$inputs = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
$expected = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
foreach ($entry in (git -C $repository ls-tree -r '--format=%(objectmode)%x09%(objectname)%x09%(path)' $Commit -- PurviewInternals/ LICENSE build/metadata/)) {
    $mode, $blob, $path = $entry -split '\t', 3
    if ($releaseFiles.Keys -ccontains $path) {
        $expected.Add($releaseFiles[$path], $blob)
    }
    elseif ($path -cmatch '^PurviewInternals/(internal/)?functions/.+\.ps1$' -or $path -ceq $moduleFile) {
        $inputs.Add($path, $blob)
    }
    elseif ($path -cin $moduleAssets) {
        $expected.Add($path, $blob)
    }
    elseif ($path.StartsWith('build/metadata/', [StringComparison]::Ordinal)) {
        continue
    }
    else {
        throw "Unexpected release source $path."
    }
    if ($mode -notin '100644', '100755') {
        throw "Unsupported release inventory entry $path."
    }
}
if ($expected.Count -ne ($moduleAssets.Count + $releaseFiles.Count) -or !$inputs.ContainsKey($moduleFile) -or !$inputs.ContainsKey($transport)) {
    throw 'Incomplete release source inventory.'
}

function ConvertTo-ReleaseMetadataLookup([string] $Text) {
    # Pin the complete development helper so edits to the fallback require review.
    $development = @'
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
'@
    $release = @'
function Get-PurviewReleaseMetadataPath {
    param([string] $Name)

    return Join-Path $PSScriptRoot "metadata/$Name"
}
'@
    $ast = [Management.Automation.Language.Parser]::ParseInput($Text, [ref] $null, [ref] $null)
    $helpers = $ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq 'Get-PurviewReleaseMetadataPath'
    }, $true)
    if ($helpers.Count -ne 1 -or
        !$helpers[0].Extent.Text.Equals($development.Replace("`r`n", "`n"), [StringComparison]::Ordinal)) {
        throw 'Unexpected development metadata lookup in PortalTransport.ps1.'
    }
    $extent = $helpers[0].Extent
    return $Text.Substring(0, $extent.StartOffset) + $release.Replace("`r`n", "`n") + $Text.Substring($extent.EndOffset)
}

function Get-ReleaseModulePayload([string] $Source) {
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    function Read-SourceText([string] $Path) {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $Source $Path))
        if ((Get-GitBlobId $bytes $bytes.Length) -cne $inputs[$Path]) {
            throw "Module input $Path differs from the release commit."
        }
        $utf8.GetString($bytes).TrimStart([char]0xfeff).Replace("`r`n", "`n")
    }

    # Keep the Utility bootstrap. Fail closed if the development loader changes.
    $loader = @'
foreach ($directory in 'internal/functions', 'functions') {
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot $directory) -Filter *.ps1 -File -Recurse) {
        . $file.FullName
    }
}
'@
    $loader = $loader.Replace("`r`n", "`n")
    $root = (Read-SourceText $moduleFile).TrimEnd()
    if (!$root.EndsWith($loader, [StringComparison]::Ordinal)) {
        throw 'Unexpected development module loader.'
    }
    $body = [Text.StringBuilder]::new($root.Substring(0, $root.Length - $loader.Length))
    [string[]] $paths = @($inputs.Keys)
    [Array]::Sort($paths, [StringComparer]::Ordinal)
    foreach ($directory in 'internal/functions', 'functions') {
        foreach ($path in $paths) {
            if (!$path.StartsWith("PurviewInternals/$directory/", [StringComparison]::Ordinal)) { continue }
            $text = Read-SourceText $path
            if ($path -ceq $transport) {
                $text = ConvertTo-ReleaseMetadataLookup $text
            }
            $null = $body.Append($text).Append("`n`n")
        }
    }
    return ,$utf8.GetBytes($body.ToString())
}

function Assert-StagedRelease([string] $Root) {
    $rootItem = Get-Item -LiteralPath $Root -Force
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The release stage must be a directory without links.'
    }
    $items = @(Get-ChildItem -LiteralPath $Root -Recurse -Force)
    $files = @($items | Where-Object { -not $_.PSIsContainer })
    $directories = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $null = $directories.Add('PurviewInternals')
    $null = $directories.Add('PurviewInternals/metadata')
    $remaining = [Collections.Generic.HashSet[string]]::new($expected.Keys, [StringComparer]::Ordinal)
    foreach ($item in $items) {
        $path = [IO.Path]::GetRelativePath($Root, $item.FullName).Replace([IO.Path]::DirectorySeparatorChar, '/')
        $found = if ($item.PSIsContainer) { $directories.Remove($path) } else { $remaining.Remove($path) }
        if (!$found -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Staged artifact files differ from the release inventory.'
        }
    }
    if ($remaining.Count -or $directories.Count) { throw 'Staged artifact files differ from the release inventory.' }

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

$Destination = [IO.Path]::TrimEndingDirectorySeparator($Destination)
$workParent = [IO.Path]::GetTempPath()
if (!$VerifyOnly) {
    if (Test-Path -LiteralPath $Destination) {
        throw "Release destination already exists: $Destination"
    }
    $workParent = [IO.Path]::GetDirectoryName($Destination)
    $null = [IO.Directory]::CreateDirectory($workParent)
}
$work = if ($IsWindows) {
    (New-Item -Path $workParent -Name ('.purview-stage-' + [guid]::NewGuid()) -ItemType Directory).FullName
}
else {
    mktemp -d (Join-Path $workParent '.purview-stage-XXXXXXXX')
}
try {
    $stage = Join-Path $work 'candidate'
    $archive = Join-Path $work 'module.zip'
    git -C $repository -c core.autocrlf=false archive --format=zip --output=$archive $Commit -- PurviewInternals/
    # Rebuild in separate scratch space on every verification, including after signing.
    $sourceRoot = Join-Path $work 'source'
    Expand-Archive -LiteralPath $archive -DestinationPath $sourceRoot
    $payload = Get-ReleaseModulePayload $sourceRoot
    $expected.Add($moduleFile, (Get-GitBlobId $payload $payload.Length))
    if ($VerifyOnly) {
        Assert-StagedRelease $Destination
        return
    }

    $null = [IO.Directory]::CreateDirectory((Join-Path $stage 'PurviewInternals'))
    [IO.File]::WriteAllBytes((Join-Path $stage $moduleFile), $payload)
    foreach ($path in $moduleAssets) {
        [IO.File]::Copy((Join-Path $sourceRoot $path), (Join-Path $stage $path))
    }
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
