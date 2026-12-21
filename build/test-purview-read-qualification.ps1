<#
.SYNOPSIS
Exercises metadata-only qualification with synthetic Purview responses.

.DESCRIPTION
Uses the module's read cmdlets with a synthetic connection and an offline proxy
fixture. Checks account and tenant gating, first-page metadata, and conditional
audit continuation. Run in a fresh PowerShell process.

.EXAMPLE
pwsh -NoProfile -NonInteractive -File ./build/test-purview-read-qualification.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$DebugPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'

if (Get-Module -Name PurviewInternals) {
    throw 'Run the synthetic qualification harness in a fresh PowerShell process.'
}

$manifest = Join-Path $PSScriptRoot '../PurviewInternals/PurviewInternals.psd1'
$module = $null
try {
    $module = Import-Module $manifest -PassThru
    $results = & $module {
        $expectedAccount = 'qualifier@example.test'
        $script:fixtureTenant = 'synthetic-tenant'
        $script:fixtureToken = 'synthetic+/%2B=='

        function script:Invoke-WebRequest { throw 'Network access is disabled in the synthetic harness.' }
        function script:Invoke-RestMethod { throw 'Network access is disabled in the synthetic harness.' }
        function script:Get-PurviewPageHeader {
            param([string]$Page)

            if ($Page -notin @('Device', 'Audit')) {
                throw 'Unexpected synthetic page profile.'
            }

            @{}
        }

        function script:Invoke-PurviewProxyRequest {
            param($Path, $Method, $Headers, $TenantId, [switch]$RawResponse)

            if ($Method -ne 'Get' -or $TenantId -ne $script:fixtureTenant -or $RawResponse) {
                throw 'Unexpected synthetic request.'
            }

            switch ($Path) {
                '/mtp/ndr/dlpmachines?lookingBackInDays=30&pageSize=50&pageIndex=1' {
                    $script:fixtureReads.Add('device-first')
                    return @(
                        [pscustomobject]@{ ComputerDnsName = 'fixture-a'; LastSeen = '2026-01-01T00:00:00Z' }
                        [pscustomobject]@{ ComputerDnsName = 'fixture-b'; LastSeen = '2026-01-02T00:00:00Z' }
                    )
                }
                '/adtsch/AuditLogSearch?pageSize=150' {
                    $token = $Headers['x-ms-continuationtoken']
                    if (-not $token) {
                        $script:fixtureReads.Add('audit-first')
                        return [pscustomobject]@{
                            pageResult = @([pscustomobject]@{
                                createdTimeUtc = '2026-01-01T00:00:00Z'
                                searchUser = 'fixture-user@example.test'
                            })
                            continuationToken = if ($script:fixtureHasContinuation) { $script:fixtureToken } else { $null }
                            pageNumber = 0
                            pageSize = 150
                        }
                    }
                    if ($script:fixtureHasContinuation -and $token -ceq $script:fixtureToken) {
                        $script:fixtureReads.Add('audit-next')
                        return [pscustomobject]@{ pageResult = @(); pageNumber = 1; pageSize = 150 }
                    }
                    throw 'Unexpected synthetic continuation.'
                }
                default { throw 'Unexpected synthetic route.' }
            }
        }

        $scenarios = @(
            @{ Name = 'disconnected'; Reads = 0 }
            @{ Name = 'unvalidated'; Username = $expectedAccount; TenantId = $script:fixtureTenant; Reads = 0 }
            @{ Name = 'wrong-account'; Username = 'other@example.test'; TenantId = $script:fixtureTenant; Reads = 0 }
            @{ Name = 'wrong-tenant'; Username = $expectedAccount; TenantId = 'other-synthetic-tenant'; Reads = 0 }
            @{ Name = 'one-page'; Username = $expectedAccount; TenantId = $script:fixtureTenant; Reads = 2 }
            @{ Name = 'continuation'; Username = $expectedAccount; TenantId = $script:fixtureTenant; Reads = 3 }
        )
        foreach ($scenario in $scenarios) {
            $script:fixtureReads = [System.Collections.Generic.List[string]]::new()
            $script:fixtureHasContinuation = $scenario.Name -eq 'continuation'
            $script:purviewPortalConnection = if ($scenario.Username) {
                [pscustomobject]@{
                    Username = $scenario.Username
                    TenantId = $scenario.TenantId
                    Validated = $scenario.Name -ne 'unvalidated'
                }
            }
            $script:purviewPortalSession = if ($scenario.Username) {
                [Microsoft.PowerShell.Commands.WebRequestSession]::new()
            }
            $script:purviewRetainedBrowserProfile = if ($scenario.Name -eq 'continuation') {
                @{ Connection = $script:purviewPortalConnection; WebSession = $script:purviewPortalSession }
            }
            $status = Get-PurviewConnection -Status
            if ($status.Connected -ne [bool]$scenario.Username -or
                $status.HasRetainedBrowserProfile -ne ($scenario.Name -eq 'continuation') -or
                $status.AccountVerification -ne 'Unknown' -or $status.ResourceTenantVerification -ne 'Unknown') {
                throw 'Unexpected synthetic connection status.'
            }

            $connection = Get-PurviewConnection
            # These are fixture identities. A live run needs separately verified session identity.
            $identityMatches = $connection.Validated -eq $true -and
                $connection.Username -eq $expectedAccount -and $connection.TenantId -eq $script:fixtureTenant
            $result = [ordered]@{ Scenario = $scenario.Name; Mode = 'synthetic'; Status = 'blocked' }
            $result.ConnectionStatus = $status

            if ($identityMatches) {
                $devices = @(Get-PurviewDevice -TenantId $script:fixtureTenant)
                $history = Get-PurviewAuditSearchResult -TenantId $script:fixtureTenant
                $summary = $history | Get-PurviewAuditSearchSummary
                if (
                    $devices.Count -ne 2 -or
                    $history.Records -isnot [array] -or
                    $history.RecordCount -ne 1 -or
                    $summary.UniqueUserCount -ne 1 -or
                    -not [object]::ReferenceEquals($summary.Raw, $history)
                ) {
                    throw 'Unexpected synthetic qualification shape or count.'
                }

                $result.Status = 'passed'
                $result.DevicePageIndex = 1
                $result.DeviceCount = $devices.Count
                $result.DeviceFields = @('Name', 'LastSeen') | Where-Object { $devices[0].PSObject.Properties[$_] }
                $result.AuditRecordsShape = 'array'
                $result.AuditRecordCount = $history.RecordCount
                $result.AuditSummaryFields = @('EarliestCreationTime', 'LatestCreationTime', 'UniqueUserCount') |
                    Where-Object { $summary.PSObject.Properties[$_] }
                if ($result.DeviceFields.Count -ne 2 -or $result.AuditSummaryFields.Count -ne 3) {
                    throw 'Unexpected synthetic qualification fields.'
                }

                if ($history.HasMorePages) {
                    $next = Get-PurviewAuditSearchResult -TenantId $script:fixtureTenant -ContinuationToken $history.ContinuationToken
                    $result.TokenRoundTrip = $next.PageNumber -eq 1 -and $script:fixtureReads.Contains('audit-next')
                    if (-not $result.TokenRoundTrip) { throw 'Unexpected synthetic continuation result.' }
                }
            }

            $result.ReadRequests = $script:fixtureReads.Count
            if ($result.ReadRequests -ne $scenario.Reads) {
                throw 'Unexpected synthetic qualification request count.'
            }
            [pscustomobject]$result
        }
    }
    ConvertTo-Json -InputObject @($results) -Depth 4
}
catch {
    throw 'Synthetic Purview read qualification failed.'
}
finally {
    if ($module) { Remove-Module $module -ErrorAction SilentlyContinue }
}
