[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ModulePath
)

$ErrorActionPreference = 'Stop'
$resolvedModulePath = (Resolve-Path -LiteralPath $ModulePath).ProviderPath
$manifest = Join-Path $resolvedModulePath 'PurviewInternals.psd1'
Push-Location -LiteralPath (Split-Path -Parent $resolvedModulePath)
try {
    $expected = (Import-PowerShellDataFile -LiteralPath $manifest).FunctionsToExport
    $module = Import-Module -Name $manifest -PassThru
    if (-not $module.ExportedFunctions.Count -or
        (Compare-Object $expected @($module.ExportedFunctions.Keys) -CaseSensitive)) {
        throw 'Installed functions differ from the manifest.'
    }
    # A forced reload must still resolve Utility commands such as ConvertFrom-Json.
    $module = Import-Module -Name $manifest -Force -PassThru
    $help = Get-Help -Name PurviewInternals\Get-PurviewDiscoveryRoute -Full
    if (!$help.Synopsis -or !$help.examples.example -or 'StableOnly' -notin $help.parameters.parameter.name) {
        throw 'Installed discovery command is missing comment-based help.'
    }
    $metadataPaths = & $module {
        Get-PurviewSurfaceRegistryPath
        Get-PurviewSpecCandidateArtifactPath
    }
    foreach ($path in $metadataPaths) {
        if ([IO.Path]::GetDirectoryName($path) -cne (Join-Path $resolvedModulePath 'metadata')) {
            throw "Metadata resolved outside the packaged module: $path"
        }
    }

    $route = Get-PurviewDiscoveryRoute -StableOnly | Where-Object {
        $_.name -ceq 'GetToken' -and $_.path -ceq '/api/Auth/getToken'
    }
    if (-not $route) {
        throw 'Expected the stable GetToken route in the packaged registry.'
    }

    $candidate = Get-PurviewNodocSpecCandidate -Surface Portal | Where-Object {
        $_.path -ceq '/api/Auth/getToken' -and
            $_.operationId -ceq 'PurviewPortal.Auth.GetToken' -and
            $_.source -ceq 'nodoc-purview-portal'
    }
    if (-not $candidate) {
        throw 'Expected the known GetToken fallback spec candidate.'
    }
}
finally {
    Pop-Location
}
