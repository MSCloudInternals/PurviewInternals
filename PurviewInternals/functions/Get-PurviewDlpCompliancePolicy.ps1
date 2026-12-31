function Get-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Gets DLP compliance policies from Purview.

    .PARAMETER AdminDetail
    Reads Admin diagnostics for one policy GUID supplied through Identity. Use this
    separately from the inventory views. Does not return matches or raw results.

    .EXAMPLE
    Get-PurviewDlpCompliancePolicy -Identity $policy.Guid -AdminDetail

    Checks distribution and simulation status for one policy.

    .PARAMETER WithDiagnostics
    Reports aggregate status, simulation flags, item counts, update time and availability
    of distribution results and error metadata. Omits payload contents. Cannot be combined
    with Status, Summary or Raw. Counts do not establish enforcement or simulation completion.

    .EXAMPLE
    Get-PurviewDlpCompliancePolicy -WithDiagnostics -Identity 'Devices Pilot'

    Checks aggregate diagnostics for an exact policy match.

    .PARAMETER Status
    Shows reported policy mode, distribution and sync states, simulation status and location counts.
    Counts and sync success do not establish enforcement. Cannot be combined with Summary or Raw.

    .EXAMPLE
    Get-PurviewDlpCompliancePolicy -Status -Identity 'Devices Pilot'

    Checks reported status using the full policy list.

    .EXAMPLE
    Get-PurviewDlpCompliancePolicy -Identity 'Finance DLP policy'

    Looks up the DLP compliance policy by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Alias('S')]
        [switch]$Summary,

        [string]$TenantId,

        [Alias('Name', 'PolicyId', 'Guid')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [switch]$Raw,

        [switch]$Status,

        [switch]$WithDiagnostics,

        [switch]$AdminDetail
    )

    if ($AdminDetail) {
        $policyGuid = Get-PurviewComplianceAssignedGuid -Value $Identity
        if (-not $policyGuid -or $Status -or $WithDiagnostics -or $Summary -or $Raw) {
            throw '-AdminDetail requires -Identity with one assigned policy GUID and cannot be combined with other views.'
        }

        $ErrorActionPreference = 'Stop'
        $previousError = if ($global:Error.Count -gt 0) { $global:Error[0] }
        try {
            $session = $script:purviewPortalSession
            $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
            $tenant = Resolve-PurviewSessionTenantId -WebSession $session -TenantId $TenantId
            if (-not $session -or $tenant -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9.-]*\z') {
                throw 'Missing session or invalid tenant.'
            }

            $request = Get-PurviewDlpAdminRequest -TenantId $tenant
            Assert-PurviewConnectionNotDisconnected @guard
            $response = Invoke-PurviewAdminApiCommand @request -CmdletName 'Get-DlpCompliancePolicy' -WebSession $session `
                -Parameters @{ Identity = $policyGuid; DistributionDetail = $true } `
                -RequireHttp200 -PreserveJsonArray -PreserveJsonDateStrings
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            foreach ($field in '@adminapi.warnings', '@odata.warnings') {
                $warnings = $response.$field
                if ($null -ne $warnings -and ($warnings -isnot [array] -or $warnings.Length)) {
                    throw 'Unexpected policy detail warnings.'
                }
            }
            $report = Get-PurviewPolicyReport -Response $response -ResourceName GetDlpCompliancePolicy `
                -View DlpDiagnostics -Detail
            $exchangeId = $response.value[0].ExchangeObjectId
            if ($report.Guid -ne $policyGuid -or
                ($null -ne $exchangeId -and (Get-PurviewComplianceAssignedGuid -Value $exchangeId) -ne $policyGuid) -or
                $report.IsSimulationPolicy -isnot [bool] -or [string]::IsNullOrWhiteSpace($report.DistributionStatus) -or
                [string]::IsNullOrWhiteSpace($report.DistributionSyncStatus)) {
                throw 'Incomplete or mismatched policy detail.'
            }
            Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
            if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        }
        catch {
            Clear-PurviewAuthErrorHistory -Previous $previousError
            throw 'Unable to verify DLP policy distribution detail. Check the policy GUID and active Purview connection.'
        }
        $report
        return
    }

    if ($WithDiagnostics -and ($Status -or $Summary -or $Raw)) {
        throw '-WithDiagnostics cannot be combined with -Status, -Summary or -Raw.'
    }

    if ($Status -and ($Summary -or $Raw)) {
        throw '-Status cannot be combined with -Summary or -Raw.'
    }

    if ($Raw -and ($Identity)) {
        throw '-Raw cannot be combined with -Identity.'
    }

    $routeName = if ($Summary) { 'GetDlpCompliancePolicySummary' } else { 'GetDlpCompliancePolicy' }
    try {
        $response = Invoke-PurviewRegisteredRoute -Name $routeName -TenantId $TenantId -PreserveJsonArray `
            -PreserveJsonDateStrings:$WithDiagnostics -RequireHttp200:($Status -or $WithDiagnostics) `
            -ValidateJsonMemberNames:($Status -or $WithDiagnostics)
    }
    catch {
        if ($Status -or $WithDiagnostics) { throw 'Unable to retrieve DLP policy status.' }
        throw
    }

    if ($WithDiagnostics) {
        Get-PurviewPolicyReport -Response $response -ResourceName $routeName -View DlpDiagnostics -Identity $Identity
        return
    }

    if ($Status) {
        Get-PurviewPolicyReport -Response $response -ResourceName $routeName -View DlpStatus -Identity $Identity
        return
    }

    if (-not ($Identity)) {
        Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName $routeName
        return
    }

    Resolve-PurviewDataInsightsResult -Response $response -ResourceName $routeName | Where-Object {
        Test-PurviewDlpIdentifier -Values @($_.Name, $_.DisplayName, $_.Identity, $_.PolicyId, $_.Guid, $_.ImmutableId, $_.Id) -Target $Identity
    }
}
