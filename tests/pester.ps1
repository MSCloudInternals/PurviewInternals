param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [Alias('Show')]
    $Output = 'None',

    [switch]$PassThru
)

Write-Host 'Starting Tests'
Write-Host 'Importing Module'

$global:testroot = $PSScriptRoot
$repositoryRoot = Join-Path $PSScriptRoot '..'
$moduleRoot = Join-Path $repositoryRoot 'PurviewInternals'
$testResultsPath = Join-Path $repositoryRoot 'TestResults'

Remove-Module PurviewInternals -ErrorAction Ignore
Import-Module (Join-Path $moduleRoot 'PurviewInternals.psd1') -Force
Import-Module Pester -MinimumVersion 5.0 -MaximumVersion 5.999 -ErrorAction Stop

$null = New-Item -Path $testResultsPath -ItemType Directory -Force

$config = [PesterConfiguration]::Default
$config.TestResult.Enabled = $true
$config.TestResult.OutputPath = Join-Path $testResultsPath 'TEST-PurviewInternals.xml'
$config.Run.Path = $PSScriptRoot
$config.Run.PassThru = $true
$config.Output.Verbosity = $Output

$results = Invoke-Pester -Configuration $config

if ($results.FailedCount -gt 0) {
    throw "$($results.FailedCount) / $($results.TotalCount) tests failed!"
}

if ($PassThru) {
    return $results
}
