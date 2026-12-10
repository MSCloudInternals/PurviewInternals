function Get-PurviewMipSavedQuery {
    <#
    .SYNOPSIS
        Reads the directory response for Content Explorer saved queries.
    .DESCRIPTION
        Issues one directory GET and returns the response envelope through the standard proxy decoder.
        Inspect ResultData and the accompanying service metadata directly. Historical portal captures
        showed null ResultData. Populated structure, status meanings, and continuation are unverified.
    .PARAMETER PageSize
        Optional page size to send to the service.
    .PARAMETER Filter
        Optional filter expression to send to the service.

    .PARAMETER TenantId
        Tenant for the read. Defaults to the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateRange(1, 2147483647)]
        [int]$PageSize,

        [string]$Filter,

        [string]$TenantId
    )

    $queryParts = @(
        if ($PSBoundParameters.ContainsKey('PageSize')) {
            "PageSize=$PageSize"
        }
        if ($PSBoundParameters.ContainsKey('Filter')) {
            'Filter=' + [uri]::EscapeDataString($Filter)
        }
    )
    $querySuffix = if ($queryParts.Count) { '?' + ($queryParts -join '&') } else { '' }

    return Invoke-PurviewRegisteredRoute -Name 'GetMipSavedQueries' -TenantId $TenantId -PlaceholderValues @{ QuerySuffix = $querySuffix } -AllowUnstable
}
