function Get-PurviewAutoSensitivityLabelPolicy {
    <#
    .SYNOPSIS
    Gets auto-labeling policies from Purview.

    .EXAMPLE
    Get-PurviewAutoSensitivityLabelPolicy | Select-Object -First 5

    Shows up to five auto-labeling policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAutoSensitivityLabelPolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetAutoSensitivityLabelPolicy'
}
