function Get-PurviewAutoSensitivityLabelPolicy {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAutoSensitivityLabelPolicy' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetAutoSensitivityLabelPolicy'
}
