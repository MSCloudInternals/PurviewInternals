function Get-PurviewSensitivityLabel {
    <#
    .SYNOPSIS
    Gets sensitivity labels from Purview.

    .EXAMPLE
    Get-PurviewSensitivityLabel | Select-Object -First 5

    Shows up to five sensitivity labels visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetSensitivityLabel' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetSensitivityLabel'
}
