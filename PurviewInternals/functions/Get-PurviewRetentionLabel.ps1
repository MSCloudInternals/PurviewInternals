function Get-PurviewRetentionLabel {
    <#
    .SYNOPSIS
    Gets retention labels from Purview.

    .EXAMPLE
    Get-PurviewRetentionLabel | Select-Object -First 5

    Shows up to five retention labels visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetRetentionLabel' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetRetentionLabel'
}
