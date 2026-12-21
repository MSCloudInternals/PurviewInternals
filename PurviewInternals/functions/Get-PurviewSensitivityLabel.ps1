function Get-PurviewSensitivityLabel {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetSensitivityLabel' -TenantId $TenantId
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetSensitivityLabel'
}
