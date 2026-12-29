function Get-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Gets DLP compliance rules from Purview.

    .PARAMETER Policy
    Filters local inventory policy fields. These may be blank or unassigned.

    .PARAMETER ScopedPolicyGuid
    Reads rules for one assigned policy GUID and verifies them against inventory.
    Both reads require HTTP 200. Timestamp-shaped names remain literal strings.
    Returns only inventory Name, rule Guid and verified Policy. Incompatible with Raw and Policy.

    .PARAMETER Identity
    Exact, case-insensitive inventory rule name or identifier.

    .EXAMPLE
    Get-PurviewDlpComplianceRule -ScopedPolicyGuid '55555555-5555-5555-5555-555555555555' -Identity 'Finance DLP rule'

    Verifies all returned relationships before filtering by inventory name.

    .EXAMPLE
    Get-PurviewDlpComplianceRule -Identity 'Finance DLP rule'

    Looks up the DLP compliance rule by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [Alias('Name', 'RuleId', 'Guid')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Policy,

        [switch]$Raw,

        [guid]$ScopedPolicyGuid
    )

    if ($PSBoundParameters.ContainsKey('ScopedPolicyGuid')) {
        if ($Raw -or $Policy) { throw '-ScopedPolicyGuid cannot be combined with -Raw or -Policy.' }
        if ($ScopedPolicyGuid -eq [guid]::Empty) { throw '-ScopedPolicyGuid requires a nonempty policy GUID.' }

        Get-PurviewScopedDlpRule -PolicyGuid $ScopedPolicyGuid -TenantId $TenantId -Identity $Identity
        return
    }

    if ($Raw -and ($Identity -or $Policy)) {
        throw '-Raw cannot be combined with -Identity or -Policy.'
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpComplianceRule' -TenantId $TenantId -PreserveJsonArray

    if (-not ($Identity -or $Policy)) {
        Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetDlpComplianceRule'
        return
    }

    Resolve-PurviewDataInsightsResult -Response $response -ResourceName 'GetDlpComplianceRule' | Where-Object {
        (-not $Identity -or (Test-PurviewDlpIdentifier -Values @($_.Name, $_.DisplayName, $_.Identity, $_.RuleId, $_.Guid, $_.ImmutableId, $_.Id) -Target $Identity)) -and
            (-not $Policy -or (Test-PurviewDlpIdentifier -Values @($_.Policy, $_.PolicyId, $_.PolicyName, $_.PolicyGuid) -Target $Policy))
    }
}
