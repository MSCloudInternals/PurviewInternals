function Get-PurviewSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Gets sensitivity label policies from Purview.

    .EXAMPLE
    Get-PurviewSensitivityLabelPolicy | Select-Object -First 5

    Shows up to five sensitivity label policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetSensitivityLabelPolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetSensitivityLabelPolicy'
}
