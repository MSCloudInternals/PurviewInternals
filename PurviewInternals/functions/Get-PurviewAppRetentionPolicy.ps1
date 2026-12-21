function Get-PurviewAppRetentionPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAppRetentionPolicy' -TenantId $TenantId -AllowUnstable
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetAppRetentionPolicy'
}
