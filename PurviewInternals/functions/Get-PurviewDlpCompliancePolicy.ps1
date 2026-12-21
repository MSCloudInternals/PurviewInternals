function Get-PurviewDlpCompliancePolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [switch]$Summary,

        [string]$TenantId,

        [Alias('Name', 'PolicyId', 'Guid')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity
    )

    $routeName = if ($Summary) { 'GetDlpCompliancePolicySummary' } else { 'GetDlpCompliancePolicy' }
    $response = Invoke-PurviewRegisteredRoute -Name $routeName -TenantId $TenantId

    if (-not $Identity) {
        return $response
    }

    $records = $response.ResultData ?? $response.value
    $records | Where-Object {
        @($_.Name, $_.DisplayName, $_.Identity, $_.PolicyId, $_.Guid, $_.ImmutableId, $_.Id) -contains $Identity
    }
}
