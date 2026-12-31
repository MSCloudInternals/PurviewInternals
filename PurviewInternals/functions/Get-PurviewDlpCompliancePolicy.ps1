function Get-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Gets DLP compliance policies from Purview.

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

        [switch]$WithDiagnostics
    )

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
