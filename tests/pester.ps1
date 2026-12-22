[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'The test runner reports progress without modifying its result stream.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Preserves the existing global test root.')]
param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [Alias('Show')]
    $Output = 'None',

    [switch]$PassThru,

    [switch]$Focused,

    [string[]]$Path,

    [string[]]$FullName
)

if ($Focused -and $Path.Count -gt 0) {
    throw 'Specify either -Focused or -Path.'
}

$hasSelection = $Path.Count -gt 0 -or $FullName.Count -gt 0

Write-Information 'Starting Tests' -InformationAction Continue
Write-Information 'Importing Module' -InformationAction Continue

Set-Variable -Name testroot -Value $PSScriptRoot -Scope Global
$repositoryRoot = Join-Path $PSScriptRoot '..'
$moduleRoot = Join-Path $repositoryRoot 'PurviewInternals'

Remove-Module PurviewInternals -ErrorAction Ignore
Import-Module (Join-Path $moduleRoot 'PurviewInternals.psd1') -Force -ErrorAction Stop

Import-Module Pester -RequiredVersion 6.2.0 -ErrorAction Stop

$pester = (Get-Command Invoke-Pester -Module Pester).Module
$suite = if ($hasSelection) { 'Targeted' } elseif ($Focused) { 'Focused' } else { 'Full' }
Write-Information "$suite suite on PowerShell $($PSVersionTable.PSVersion) ($((Get-Process -Id $PID).Path)), Pester $($pester.Version)" -InformationAction Continue

$config = [PesterConfiguration]::Default
if ($Focused) {
    $config.Run.Path = @(
        (Join-Path $PSScriptRoot 'general/Module.Tests.ps1')
        (Join-Path $PSScriptRoot 'general/ArchitectureGuardrails.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewAdminApiCommand.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/EndpointDlpPolicyConfigSafety.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Set-PurviewEndpointDlpCap.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Remove-PurviewEndpointDlpEntryRoundTrip.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Set-PurviewEndpointDlpUnallowedEntry.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Wait-PurviewEndpointDlpPathReadback.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Wait-PurviewPolicyConfigReadback.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Set-PurviewConnectionSettings.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Update-PurviewConnectionSettings.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewConnection.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Disconnect-PurviewPortal.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewConfirmation.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewBrowserAuthentication.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/PurviewBrowserDevToolsCommand.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Connect-PurviewBrowserProfileLifetime.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Connect-PurviewSso.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/PurviewAuthenticationHardening.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDevice.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDeviceHealth.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewDlpAlertInsight.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Invoke-PurviewProxyRequest.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/PurviewDlpCompliancePolicy.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/ComplianceAdminCrud.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/NodocVerifiedGetters.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/SensitivityAndRetentionCrud.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/AutoSensitivityAndFilePlan.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/PipelineErgonomics.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewEDiscoveryCase.Tests.ps1')
        (Join-Path $PSScriptRoot 'functions/Get-PurviewAuditSearchHistory.Tests.ps1')
    )
}
else {
    $config.Run.Path = if ($Path.Count -gt 0) { $Path } else { $PSScriptRoot }
}
if (-not ($hasSelection -or $Focused)) {
    $testResultsPath = Join-Path $repositoryRoot 'TestResults'
    $null = New-Item -Path $testResultsPath -ItemType Directory -Force
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputPath = Join-Path $testResultsPath 'TEST-PurviewInternals.xml'
}
if ($FullName.Count -gt 0) {
    $config.Filter.FullName = $FullName
}

$config.Run.PassThru = $true
$config.Output.Verbosity = $Output

$results = Invoke-Pester -Configuration $config

Write-Information "Passed: $($results.PassedCount), failed: $($results.FailedCount), skipped: $($results.SkippedCount), total: $($results.TotalCount)" -InformationAction Continue

if ($results.Result -ne 'Passed' -or $results.TotalCount -eq 0 -or ($hasSelection -and $results.PassedCount -eq 0)) {
    throw "Pester returned $($results.Result) with $($results.PassedCount) passed and $($results.FailedCount) failed across $($results.TotalCount) tests."
}

if ($PassThru) {
    return $results
}
