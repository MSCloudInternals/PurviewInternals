function Get-PurviewDlpEdmSchema {
    <#
    .SYNOPSIS
        Reads the directory response for DLP Exact Data Match schemas.
    .DESCRIPTION
        Issues one directory GET and streams the returned records through the standard proxy decoder.
        Historical portal captures showed null ResultData. Populated structure, status meanings,
        and continuation are unverified.
    .PARAMETER TenantId
        Tenant for the read. Defaults to the connected tenant.
    .PARAMETER Raw
        Returns the response envelope with ResultData and service metadata.

    .EXAMPLE
    Get-PurviewDlpEdmSchema | Select-Object -First 5

    Shows up to five exact data match schemas from the preview route.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpEdmSchemas' -TenantId $TenantId -AllowUnstable -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetDlpEdmSchemas'
}
