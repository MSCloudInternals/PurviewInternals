param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [Alias('Show')]
    $Output = 'None',

    [switch]$PassThru,

    [switch]$Focused
)

Write-Host 'Starting Tests'
Write-Host 'Importing Module'

$global:testroot = $PSScriptRoot
$repositoryRoot = Join-Path $PSScriptRoot '..'
$moduleRoot = Join-Path $repositoryRoot 'PurviewInternals'

Remove-Module PurviewInternals -ErrorAction Ignore
Import-Module (Join-Path $moduleRoot 'PurviewInternals.psd1') -Force -ErrorAction Stop

Import-Module Pester -RequiredVersion 6.2.0 -ErrorAction Stop

$pester = (Get-Command Invoke-Pester -Module Pester).Module
$suite = if ($Focused) { 'Focused' } else { 'Full' }
Write-Host "$suite suite on PowerShell $($PSVersionTable.PSVersion) ($((Get-Process -Id $PID).Path)), Pester $($pester.Version)"

$config = [PesterConfiguration]::Default
if ($Focused) {
    $config.Run.Path = @(
        (Join-Path $PSScriptRoot 'general/Module.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewAdminApiCommand.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Set-PurviewEndpointDlpCap.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Set-PurviewConnectionSettings.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Update-PurviewConnectionSettings.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewConnection.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Disconnect-PurviewPortal.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewConfirmation.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewBrowserAuthentication.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Connect-PurviewBrowserProfileLifetime.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDevice.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDeviceHealth.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDlpAlertInsight.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewEDiscoveryCase.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewAuditSearchHistory.Tests.ps1')
    )
}
else {
    $testResultsPath = Join-Path $repositoryRoot 'TestResults'
    $null = New-Item -Path $testResultsPath -ItemType Directory -Force
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputPath = Join-Path $testResultsPath 'TEST-PurviewInternals.xml'
    $config.Run.Path = $PSScriptRoot
}

$config.Run.PassThru = $true
$config.Output.Verbosity = $Output

$results = Invoke-Pester -Configuration $config

Write-Host "Passed: $($results.PassedCount), failed: $($results.FailedCount), skipped: $($results.SkippedCount), total: $($results.TotalCount)"

if ($results.Result -ne 'Passed' -or $results.TotalCount -eq 0) {
    throw "Pester returned $($results.Result) with $($results.FailedCount) failures across $($results.TotalCount) tests."
}

if ($PassThru) {
    return $results
}
