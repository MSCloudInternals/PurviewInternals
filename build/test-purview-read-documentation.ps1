<#
.SYNOPSIS
    Checks the README command inventory against the module's eDiscovery read exports.
#>
[CmdletBinding()]
param(
    [string]$ReadmePath = (Join-Path $PSScriptRoot '../README.md')
)

$ErrorActionPreference = 'Stop'
$manifestPath = Join-Path $PSScriptRoot '../PurviewInternals/PurviewInternals.psd1'
$module = Import-Module -Name $manifestPath -PassThru -ErrorAction Stop
$exported = @($module.ExportedFunctions.Keys | Where-Object { $_ -like 'Get-PurviewEDiscovery*' } | Sort-Object)
if ($exported.Count -eq 0) {
    throw 'The PurviewInternals module has no eDiscovery read exports to check.'
}

$documented = @(
    foreach ($line in Get-Content -LiteralPath $ReadmePath) {
        if ($line -match '^\s*-\s+`(Get-PurviewEDiscovery[\w-]*)`\s*$') {
            $Matches[1]
        }
    }
)

$issues = @(
    foreach ($name in $exported) {
        if ($name -notin $documented) {
            "Missing README command entry '$name'."
        }
    }
    foreach ($name in ($documented | Sort-Object -Unique)) {
        if ($name -notin $exported) {
            "Stale README command entry '$name' has no matching module export."
        }
    }
)
if ($issues.Count -gt 0) {
    throw ("eDiscovery README command inventory drift in '{0}'.{1}{2}" -f
        $ReadmePath, [Environment]::NewLine, ($issues -join [Environment]::NewLine))
}

Write-Host "README eDiscovery command inventory matches $($exported.Count) module exports."
