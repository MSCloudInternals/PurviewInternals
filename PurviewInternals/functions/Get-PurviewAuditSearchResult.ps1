function Get-PurviewAuditSearchResult {
    <#
    .SYNOPSIS
    Gets one page of Purview audit search history.

    .DESCRIPTION
    Returns an empty page when the service supplies an empty or null pageResult.
    A response without a usable pageResult stops the command.

    .PARAMETER PageSize
    The requested number of rows per page. Defaults to 150. Use the same page
    size with the continuation token from the preceding page.

    .PARAMETER ContinuationToken
    The opaque token returned by the preceding page. Omit it for the first page.

    .EXAMPLE
    Get-PurviewAuditSearchResult -PageSize 25

    Returns one page with Records and a continuation token. Missing totals remain null even when records are present.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [string]$ContinuationToken = '',

        [ValidateRange(1, [int]::MaxValue)]
        [int]$PageSize = 150
    )

    $headers = Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId -IncludeAcceptedStatusCode
    $headers['x-ms-continuationtoken'] = $ContinuationToken

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId -PlaceholderValues @{ PageSize = $PageSize } -ErrorAction Stop
    $page = $null
    if ($response -is [System.Management.Automation.PSCustomObject]) {
        $page = $response.PSObject.Properties['pageResult']
    }
    if ($null -eq $page -or ($null -ne $page.Value -and $page.Value -isnot [array]) -or
        ($null -ne $response.continuationToken -and $response.continuationToken -isnot [string]) -or
        (Test-PurviewComplianceAdminError -Response $response) -or
        @($page.Value | Where-Object { $null -ne $_ -and $_ -isnot [System.Management.Automation.PSCustomObject] } | Select-Object -First 1).Count -gt 0) {
        $ErrorActionPreference = 'Stop'
        throw [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Purview did not return a usable audit history page. Retry the audit history read.'),
            'PurviewAuditSearchResponseInvalid', 'InvalidData', $null
        )
    }
    $records = @($page.Value | Where-Object { $null -ne $_ })

    return [pscustomobject]@{
        PSTypeName   = 'PurviewPortal.AuditSearchResult'
        RecordCount             = $records.Count
        TotalCount              = ConvertFrom-PurviewIntegerValue $response.totalCount
        PageNumber              = ConvertFrom-PurviewIntegerValue ($response.pageNumber ?? 0)
        TotalPages              = ConvertFrom-PurviewIntegerValue $response.totalPages
        PageSize                = ConvertFrom-PurviewIntegerValue ($response.pageSize ?? 0)
        CurrentPageResultCount  = ConvertFrom-PurviewIntegerValue ($response.currentPageResultCount ?? $records.Count)
        ResultIndexOffset       = ConvertFrom-PurviewIntegerValue ($response.resultIndexOffset ?? 0)
        HasMorePages            = -not [string]::IsNullOrWhiteSpace([string]$response.continuationToken)
        ContinuationToken       = $response.continuationToken
        AuditSearchRequestMetadata = $response.auditSearchRequestMetadata
        Records                 = $records
        Raw                     = $response
    }
}
