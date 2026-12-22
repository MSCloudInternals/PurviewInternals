function Get-PurviewProtectionCompliancePolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetProtectionCompliancePolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetProtectionCompliancePolicy'
}
