function Get-PurviewDlpSensitiveInformationType {
    <#
    .SYNOPSIS
    Gets DLP sensitive information types from Purview.

    .EXAMPLE
    Get-PurviewDlpSensitiveInformationType

    Returns the current DLP sensitive information type for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSensitiveInformationType' -TenantId $TenantId -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetDlpSensitiveInformationType'
}
