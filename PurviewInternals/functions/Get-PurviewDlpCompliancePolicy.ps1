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

    $records = if ($response -is [array]) {
        $response
    }
    else {
        $response.ResultData ?? $response.value ?? $response
    }
    $records | Where-Object {
        Test-PurviewDlpIdentifier -Values @($_.Name, $_.DisplayName, $_.Identity, $_.PolicyId, $_.Guid, $_.ImmutableId, $_.Id) -Target $Identity
    }
}
