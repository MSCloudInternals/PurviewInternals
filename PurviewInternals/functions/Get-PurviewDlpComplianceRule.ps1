function Get-PurviewDlpComplianceRule {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [Alias('Name', 'RuleId', 'Guid')]
        [ValidateNotNullOrEmpty()]
        [string]$Identity,

        [ValidateNotNullOrEmpty()]
        [string]$Policy
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpComplianceRule' -TenantId $TenantId

    if (-not $Identity -and -not $Policy) {
        return $response
    }

    $records = if ($response -is [array]) {
        $response
    }
    else {
        $response.ResultData ?? $response.value ?? $response
    }
    $records | Where-Object {
        (-not $Identity -or (Test-PurviewDlpIdentifier -Values @($_.Name, $_.DisplayName, $_.Identity, $_.RuleId, $_.Guid, $_.ImmutableId, $_.Id) -Target $Identity)) -and
            (-not $Policy -or (Test-PurviewDlpIdentifier -Values @($_.Policy, $_.PolicyId, $_.PolicyName, $_.PolicyGuid) -Target $Policy))
    }
}
