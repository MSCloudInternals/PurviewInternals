function Get-PurviewDlpSensitiveInformationType {
    <#
    .SYNOPSIS
    Gets DLP sensitive information types from Purview.

    .EXAMPLE
    Get-PurviewDlpSensitiveInformationType | Select-Object -First 5 Name, Id

    Lists sample classifiers with the identifiers used in DLP rules.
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
