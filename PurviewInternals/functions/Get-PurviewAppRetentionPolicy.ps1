function Get-PurviewAppRetentionPolicy {
    <#
    .SYNOPSIS
    Gets app retention policies from Purview.

    .EXAMPLE
    Get-PurviewAppRetentionPolicy | Select-Object -First 5

    Shows up to five app retention policies visible to the current account.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAppRetentionPolicy' -TenantId $TenantId -AllowUnstable -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetAppRetentionPolicy' -ValidateRecordEnvelope
}
