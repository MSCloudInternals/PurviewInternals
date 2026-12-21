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

    $records = $response.ResultData ?? $response.value
    $records | Where-Object {
        (-not $Identity -or @($_.Name, $_.DisplayName, $_.Identity, $_.RuleId, $_.Guid, $_.ImmutableId, $_.Id) -contains $Identity) -and
            (-not $Policy -or @($_.Policy, $_.PolicyId, $_.PolicyName, $_.PolicyGuid) -contains $Policy)
    }
}
