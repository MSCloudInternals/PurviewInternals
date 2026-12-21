function Get-PurviewDlpSetting {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSetting' -TenantId $TenantId -Headers $headers
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetDlpSetting'
}
