function Get-PurviewDlpCompliancePolicy {
    <#
    .SYNOPSIS
    Gets DLP compliance policies from Purview.

    .EXAMPLE
    Get-PurviewDlpCompliancePolicy -Identity 'Finance DLP policy'

    Looks up the DLP compliance policy by its identity.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [switch]$Summary,

        [string]$TenantId,

        [Alias('Name', 'PolicyId', 'Guid')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [switch]$Raw
    )

    if ($Raw -and ($Identity)) {
        throw '-Raw cannot be combined with -Identity.'
    }

    $routeName = if ($Summary) { 'GetDlpCompliancePolicySummary' } else { 'GetDlpCompliancePolicy' }
    $response = Invoke-PurviewRegisteredRoute -Name $routeName -TenantId $TenantId -PreserveJsonArray

    if (-not ($Identity)) {
        Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName $routeName
        return
    }

    Resolve-PurviewDataInsightsResult -Response $response -ResourceName $routeName | Where-Object {
        Test-PurviewDlpIdentifier -Values @($_.Name, $_.DisplayName, $_.Identity, $_.PolicyId, $_.Guid, $_.ImmutableId, $_.Id) -Target $Identity
    }
}
