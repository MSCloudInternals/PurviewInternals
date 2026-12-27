function Get-PurviewProtectionCompliancePolicy {
    <#
    .SYNOPSIS
    Gets protection compliance policies from Purview.

    .EXAMPLE
    Get-PurviewProtectionCompliancePolicy | Select-Object -First 5

    Shows up to five protection compliance policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetProtectionCompliancePolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetProtectionCompliancePolicy'
}
