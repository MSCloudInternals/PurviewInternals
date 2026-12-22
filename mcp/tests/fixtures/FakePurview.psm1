$script:connected = $false
$script:verified = $false
$script:reads = 0
$script:revision = 0

function Write-Marker ($Value) {
    if ($env:TEST_MARKER) { Add-Content -LiteralPath $env:TEST_MARKER -Value $Value }
}

function Connect-PurviewPortal {
    [CmdletBinding()]
    param([Alias('BrowserSignIn')][switch]$Browser, [switch]$PrivateSession, [string]$KeyFilePath, [string]$TenantId)
    if ($TenantId -ne $env:PURVIEW_MCP_TENANT_ID) { throw 'Expected configured tenant' }
    if ($Browser) {
        if (-not $PrivateSession) { throw 'Expected private sign-in' }
    } elseif (-not $KeyFilePath) { throw 'Expected passkey sign-in' }
    Write-Marker 'connect'
    Write-Warning 'secret-cookie'
    Write-Information 'secret-cookie' -InformationAction Continue
    'secret-cookie'
    $script:connected = $true
}

function Disconnect-PurviewPortal {
    [CmdletBinding()]
    param()
    Write-Marker 'disconnect'
    $script:connected = $false
    'secret-cookie'
}

function Test-PurviewConnectionRefreshRequired {
    param([switch]$RequireXsrfCookie)
    if (-not $RequireXsrfCookie) { throw 'Expected XSRF check' }
    return $script:reads -eq 1 -and $script:revision -eq 0 -and $env:TEST_CHANGE -in @('refresh', 'refresh-fails') -and
        (Test-MarkerForNextRead)
}

# Set only between direct JSONL requests. The read itself can separately change status.
function Test-MarkerForNextRead {
    return $env:TEST_CHANGE_FILE -and (Test-Path -LiteralPath $env:TEST_CHANGE_FILE)
}

function Update-PurviewConnectionSettings {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Purview function used by the bridge.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates synthetic session state and writes a test receipt.')]
    [CmdletBinding()]
    param()
    Write-Marker 'refresh'
    if ($env:TEST_CHANGE -eq 'refresh-fails') { throw 'fake-secret' }
    $script:revision++
    $script:verified = $false
}

function Get-PurviewConnection {
    [CmdletBinding()]
    param([switch]$Status, [switch]$VerifyIdentity)
    if ($Status -or $VerifyIdentity) {
        if ($VerifyIdentity) {
            Write-Marker 'verify'
            $script:verified = $true
        }
        $current = $script:verified -and -not ($env:TEST_CHANGE -eq 'cookie' -and $script:revision -eq 0 -and (Test-MarkerForNextRead))
        if ($VerifyIdentity -and $env:TEST_CHANGE -eq 'cookie' -and (Test-MarkerForNextRead)) {
            $script:revision++
            $current = $true
        }
        return [pscustomobject]@{
            Connected = $script:connected
            AccountVerification = if ($current -and $env:TEST_CHANGE -ne 'unverified-account') { 'Verified' } else { 'Unknown' }
            ResourceTenantVerification = if ($current -and $env:TEST_CHANGE -ne 'unverified-tenant') { 'Verified' } else { 'Unknown' }
        }
    }
    return [pscustomobject]@{
        Username = if ($env:TEST_CHANGE -eq 'operator') { 'wrong@example.test' } else { $env:PURVIEW_MCP_OPERATOR }
        TenantId = if ($env:TEST_CHANGE -eq 'tenant') { '22222222-2222-2222-2222-222222222222' } else { $env:PURVIEW_MCP_TENANT_ID }
        RefreshedAt = $script:revision
        Cookie = 'secret-cookie'
    }
}

function Invoke-FakeRead {
    Write-Marker 'read'
    $script:reads++
    if ($env:TEST_CHANGE -eq 'during-read') { $script:verified = $false }
    if ($env:TEST_STATUS) {
        if ($env:TEST_STATUS -eq 'wrapped403') {
            try { throw 'Purview apiproxy request failed for GET. HTTP 403.' } catch { throw 'eDiscovery failed' }
        }
        if ($env:TEST_STATUS -eq 'text') { throw 'fake-secret: HTTP 403.' }
        $failure = [InvalidOperationException]::new('fake-secret')
        $failure.Data['StatusCode'] = [int]$env:TEST_STATUS
        throw $failure
    }
}

function Get-FakeRecord {
    Invoke-FakeRead
    if ($env:TEST_DATA -eq 'empty') { return }
    if ($env:TEST_DATA -eq 'malformed') { return 'fake-secret' }
    if ($env:TEST_DATA -eq 'host-overflow') {
        for ($i = 0; $i -lt 50; $i++) {
            $escaped = [string][char]1 * 500
            [pscustomobject]@{ Id = $escaped; Name = $escaped; Mode = $escaped }
        }
        return
    }
    if ($env:TEST_DATA -eq 'frame-overflow') {
        for ($i = 0; $i -lt 50; $i++) {
            $wide = [string][char]0x4E00 * 500
            [pscustomobject]@{ Id = $wide; Name = $wide; Mode = $wide }
        }
        return
    }
    [pscustomobject]@{ Id = 'first'; Name = 'x' * 530; Priority = 1; Raw = @{ Cookie = 'secret-cookie' }; Token = 'fake-secret' }
    [pscustomobject]@{ Id = 'second'; Name = 'Type [literal]'; Priority = 2; RetentionDuration = 30 }
}

function Get-PurviewRetentionRule {
    [CmdletBinding()]
    param([string]$Policy)
    Invoke-FakeRead
    $rules = @(
        [pscustomobject]@{ Name = 'First rule'; RuleId = 'r1'; PolicyId = 'policy-id' }
        [pscustomobject]@{ Name = 'Second rule'; RuleId = 'r2'; PolicyId = 'policy-id' }
        [pscustomobject]@{ Name = 'Third rule'; ImmutableIdentity = 'r3'; PolicyGuid = '33333333-3333-3333-3333-333333333333' }
        [pscustomobject]@{ Name = 'Rule without ID'; PolicyId = 'other-policy-id' }
    )
    $rules | Where-Object { -not $Policy -or $Policy -in @($_.PolicyId, $_.PolicyGuid) }
}

function Get-PurviewDlpComplianceRule {
    [CmdletBinding()]
    param([string]$Policy)
    Get-PurviewRetentionRule @PSBoundParameters
}

function Get-PurviewAlertPolicy {
    [CmdletBinding()]
    param([switch]$EnabledOnly)
    Invoke-FakeRead
    if (-not $EnabledOnly) { [pscustomobject]@{ Name = 'Disabled'; Severity = 'High'; Enabled = $false } }
    [pscustomobject]@{ Name = 'Low'; Severity = 'Low'; Enabled = $true }
    [pscustomobject]@{ Name = 'High'; Severity = 'High'; Enabled = $true }
}

function Get-PurviewDevice {
    [CmdletBinding()]
    param([int]$PageIndex, [int]$PageSize, [int]$MaxPages)
    Invoke-FakeRead
    if ($PageSize -notin 1..50 -or $MaxPages -ne 1) { throw 'Unbounded device request' }
    [pscustomobject]@{ Name = "device-$PageIndex"; SenseMachineId = 'device-id'; LastSeen = [datetime]'2025-01-01Z' }
}

function Search-PurviewActivityExplorer {
    [CmdletBinding()]
    param([datetime]$StartTime, [datetime]$EndTime, [int]$PageSize, [switch]$AsPage)
    Invoke-FakeRead
    if (-not $AsPage -or ($EndTime - $StartTime).TotalDays -notin 1..30 -or $PageSize -notin 1..50) { throw 'Unbounded search' }
    [pscustomobject]@{
        Records = @([pscustomobject]@{ Activity = 'Copy'; Happened = [datetime]'2025-01-01Z'; User = 'fake-secret' })
        HasMorePages = $true
        NextPageParameters = @{ WaterMark = 'fake-secret' }
    }
}

function Get-PurviewAuditStatus { [CmdletBinding()]param(); Invoke-FakeRead; $false }
function Get-PurviewComplianceManagerOverview {
    [CmdletBinding()]param()
    Invoke-FakeRead
    [pscustomobject]@{ OverallScore = [pscustomobject]@{ aggregatedScorePercentage = 55.34 }; UserInfo = 'fake-secret' }
}
function Get-PurviewComplianceManagerPremiumRegulationSummary { [CmdletBinding()]param(); [pscustomobject]@{ count = 3 } }
function Get-PurviewInformationProtectionTenantInfo { [CmdletBinding()]param(); Invoke-FakeRead; [pscustomobject]@{ enabled = $true } }
function Get-PurviewSharePointAipSetting { [CmdletBinding()]param(); [pscustomobject]@{ EnableAipIntegration = $true; EnableSensitivityLabelForPdf = $false } }
function Get-PurviewEndpointDlpMachineCount { [CmdletBinding()]param(); 42 }
function Get-PurviewEndpointDlpLogCollectionSetting { [CmdletBinding()]param(); [pscustomobject]@{ enabled = $false } }
function Get-PurviewForAISetting { [CmdletBinding()]param(); [pscustomobject]@{ enabled = $true; Token = 'fake-secret' } }

foreach ($noun in @(
    'SensitivityLabel', 'SensitivityLabelPolicy', 'AutoSensitivityLabelPolicy', 'RetentionLabel',
    'RetentionPolicy', 'RetentionLabelPolicy', 'DlpCompliancePolicy', 'DlpSensitiveInformationType',
    'AdaptiveScope', 'InsiderRiskPolicy', 'InsiderRiskIndicatorProfile', 'InformationBarrierPolicy',
    'InformationBarrierSegment', 'TrainableClassifier', 'CommunicationCompliancePolicy', 'EDiscoveryCase'
)) {
    Set-Item -Path "Function:Get-Purview$noun" -Value { [CmdletBinding()]param(); Get-FakeRecord }
}

Export-ModuleMember -Function '*-Purview*'
