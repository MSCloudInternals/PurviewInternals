function Get-PurviewDlpComplianceRule {
    <#
    .SYNOPSIS
    Gets DLP compliance rules from Purview.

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

        [switch]$Raw
    )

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
