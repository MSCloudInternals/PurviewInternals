function Get-PurviewDlpCompliancePolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [switch]$Summary,

        [string]$TenantId
    )

    $routeName = if ($Summary) { 'GetDlpCompliancePolicySummary' } else { 'GetDlpCompliancePolicy' }
    return Invoke-PurviewRegisteredRoute -Name $routeName -TenantId $TenantId
}
