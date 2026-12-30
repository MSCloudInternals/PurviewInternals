function Get-PurviewMipSavedQuery {
    <#
    .SYNOPSIS
        Reads the directory response for Content Explorer saved queries.
    .DESCRIPTION
        Issues one directory GET and streams the returned records through the Content Explorer page request adapter.
        Historical portal captures showed null ResultData. Populated structure, status meanings,
        and continuation are unverified.
    .PARAMETER PageSize
        Defaults to the native page size of 100.
    .PARAMETER Filter
        Overrides the default ContentExplorer filter scoped to the resource tenant.
        Custom filters are unverified.

    .PARAMETER TenantId
        Tenant for the read. Defaults to the connected tenant.
    .PARAMETER Raw
        Returns the response envelope with ResultData and service metadata.

    .EXAMPLE
    Get-PurviewMipSavedQuery -PageSize 25

    Requests a page of saved information protection queries.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [ValidateRange(1, 2147483647)]
        [int]$PageSize = 100,

        [ValidateNotNullOrWhiteSpace()]
        [string]$Filter,

        [string]$TenantId,

        [switch]$Raw
    )

    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId = (Get-PurviewConnection).TenantId
    }
    if (-not $PSBoundParameters.ContainsKey('Filter')) {
        $root = [guid]::Empty
        if (-not [guid]::TryParseExact($TenantId, 'D', [ref]$root) -or $root -eq [guid]::Empty) {
            throw 'The Content Explorer saved-query filter requires a resource tenant GUID.'
        }
        $TenantId = $root.ToString('D')
        $Filter = "OrganizationalUnitRoot eq $TenantId and FeatureName eq 'ContentExplorer'"
    }
    $headers = Get-PurviewPageHeader -Page 'ContentExplorer' -TenantId $TenantId
    $values = @{ PageSize = $PageSize; EncodedFilter = [uri]::EscapeDataString($Filter) }
    $response = Invoke-PurviewRegisteredRoute -Name 'GetMipSavedQueries' -ContentExplorer -TenantId $TenantId -Headers $headers -PlaceholderValues $values -AllowUnstable -PreserveJsonArray
    Resolve-PurviewDataInsightsResult -Response $response -Raw:$Raw -ResourceName 'GetMipSavedQueries'
}
