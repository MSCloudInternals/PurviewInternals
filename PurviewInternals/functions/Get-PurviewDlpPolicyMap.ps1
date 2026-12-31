function Get-PurviewDlpPolicyMap {
    <#
    .SYNOPSIS
    Maps DLP rules to policies and reports policy distribution state.
    .DESCRIPTION
    Checks each policy scope against one rule inventory. Verified rows have a confirmed
    parent. NoRulesReturned marks an empty scope. Unresolved marks an inventory rule
    without a scoped match. Distribution state cannot establish enforcement.
    .PARAMETER MaxPolicies
    Stops before requesting rules if more policies are returned. Defaults to 25.
    .PARAMETER IncludeRuleImmutableId
    Adds RuleImmutableId from the scoped rule to verified rows for comparison
    with alert policy DlpRuleId. Other rows have a null value. No extra reads.
    .PARAMETER WithAlertPolicyId
    Adds AlertPolicyId from the scoped rule's configured ProtectionAlertId dependency.
    An empty dependency array or an unverified rule yields null. No extra reads.
    .PARAMETER CompareRuleState
    Adds ScopedDisabled and InventoryDisabled from the two existing reads. Missing
    values remain null. Neither value confirms enforcement.
    .PARAMETER TenantId
    Selects the tenant for all reads in the current session.
    .EXAMPLE
    Get-PurviewDlpPolicyMap | Where-Object Relationship -NE Verified
    .EXAMPLE
    Get-PurviewDlpPolicyMap -MaxPolicies 50 | Export-Csv ./policy-map.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 100)]
        [int]$MaxPolicies = 25,
        [string]$TenantId,
        [switch]$IncludeRuleImmutableId,
        [switch]$WithAlertPolicyId,
        [switch]$CompareRuleState
    )

    function ConvertTo-PurviewDlpPolicyMapEntry {
        param($Policy, $Rule, $ImmutableId, $AlertId, $ScopedDisabled)

        if ($null -ne $Rule) { Assert-PurviewDlpRuleName -Rule $Rule }
        $entry = [ordered]@{
            PSTypeName             = 'PurviewPortal.DlpPolicyMapEntry'
            Relationship           = if ($null -eq $Policy) { 'Unresolved' } elseif ($null -eq $Rule) { 'NoRulesReturned' } else { 'Verified' }
            PolicyName             = $Policy.Name
            PolicyGuid             = if ($Policy) { [guid]$Policy.Guid }
            RuleName               = $Rule.Name
            RuleGuid               = if ($Rule) { [guid]$Rule.Guid }
            Mode                   = $Policy.Mode
            DistributionStatus     = $Policy.DistributionStatus
            DistributionSyncStatus = $Policy.DistributionSyncStatus
            FailedLocations        = $Policy.FailedLocations
        }
        if ($IncludeRuleImmutableId) { $entry.RuleImmutableId = $ImmutableId }
        if ($WithAlertPolicyId) { $entry.AlertPolicyId = $AlertId }
        if ($CompareRuleState) {
            $inventoryDisabled = $Rule.Disabled
            if (($null -ne $ScopedDisabled -and $ScopedDisabled -isnot [bool]) -or
                ($null -ne $inventoryDisabled -and $inventoryDisabled -isnot [bool])) {
                throw 'Invalid DLP rule state.'
            }
            $entry.ScopedDisabled = $ScopedDisabled
            $entry.InventoryDisabled = $inventoryDisabled
        }
        [pscustomobject]$entry
    }

    $ErrorActionPreference = 'Stop'
    try {
        $session = $script:purviewPortalSession
        $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
        $tenant = Resolve-PurviewSessionTenantId -WebSession $session -TenantId $TenantId
        if (-not $session -or [string]::IsNullOrWhiteSpace($tenant)) { throw 'Missing session or tenant.' }

        Assert-PurviewConnectionNotDisconnected @guard
        $response = Invoke-PurviewRegisteredRoute -Name GetDlpCompliancePolicy -TenantId $tenant -WebSession $session `
            -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonArray -PreserveJsonDateStrings
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        if (-not [object]::ReferenceEquals($session, $script:purviewPortalSession)) { throw 'Session changed.' }
        $policies = @(Get-PurviewPolicyReport -Response $response -ResourceName GetDlpCompliancePolicy -View DlpStatus)
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw 'Unable to read complete DLP policy status for the map.'
    }
    if ($policies.Count -gt $MaxPolicies) {
        throw 'Policy count exceeds MaxPolicies. Choose a higher limit up to 100 or query a single policy with Get-PurviewDlpComplianceRule -ScopedPolicyGuid.'
    }

    try {
        $ids = @($policies | ForEach-Object { $_.Guid })
        $membership = Get-PurviewDlpRuleMembership -PolicyGuids $ids -Tenant $tenant -Session $session -Guard $guard `
            -IncludeRuleImmutableId:$IncludeRuleImmutableId -WithAlertPolicyId:$WithAlertPolicyId -CompareRuleState:$CompareRuleState
        $rows = @(
            foreach ($policy in $policies) {
                $keys = $membership.ByPolicy[$policy.Guid]
                if ($null -eq $keys) { throw 'Missing policy scope.' }
                if ($keys.Count -eq 0) { ConvertTo-PurviewDlpPolicyMapEntry -Policy $policy }
                foreach ($key in $keys) {
                    $immutable = if ($IncludeRuleImmutableId) { $membership.ImmutableIds[$key] }
                    $alertId = if ($WithAlertPolicyId) { $membership.AlertPolicyIds[$key] }
                    $disabled = $null
                    if ($CompareRuleState) { $disabled = $membership.ScopedDisabled[$key] }
                    ConvertTo-PurviewDlpPolicyMapEntry -Policy $policy -Rule $membership.Inventory[$key] `
                        -ImmutableId $immutable -AlertId $alertId -ScopedDisabled $disabled
                }
            }
            foreach ($key in $membership.Inventory.psbase.Keys) {
                if (-not $membership.Owners.ContainsKey($key)) {
                    ConvertTo-PurviewDlpPolicyMapEntry -Rule $membership.Inventory[$key]
                }
            }
        )
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        throw 'Unable to verify the DLP policy map. Check the connection and retry with complete, consistent rule data.'
    }
    $rows
}
