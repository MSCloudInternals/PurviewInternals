function Get-PurviewAuditSearchResult {
    <#
    .SYNOPSIS
    Gets one page of Purview audit search history.

    .DESCRIPTION
    Returns an empty page when the service supplies an empty or null pageResult.
    An unusable pageResult, malformed hasMorePages flag or claim of more pages
    without a usable token stops the command. By default, nonempty job error
    messages reject the page.

    .PARAMETER RedactFailedJobErrors
    Clear string errorMessage on copies of Failed rows with valid job and
    request GUIDs in Records and Raw before service error checks. Other fields,
    including search requests, remain unchanged.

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
        [int]$PageSize = 150,

        [switch]$RedactFailedJobErrors
    )

    $session = $script:purviewPortalSession
    $revision = $script:purviewConnectionRevision
    $epoch = $script:purviewDisconnectEpoch
    $headers = Get-PurviewPageHeader -Page 'Audit' -TenantId $TenantId -IncludeAcceptedStatusCode
    Assert-PurviewConnectionNotDisconnected -Epoch $epoch -ConnectionRevision $revision
    if (![object]::ReferenceEquals($session, $script:purviewPortalSession)) {
        throw 'The Purview session changed while preparing audit history. Retry from the first page.'
    }
    $headers['x-ms-continuationtoken'] = $ContinuationToken

    $response = Invoke-PurviewRegisteredRoute -Name 'GetAuditLogSearch' -Headers $headers -TenantId $TenantId `
        -ExpectedProxyGetUri "https://purview.microsoft.com/apiproxy/adtsch/AuditLogSearch?pageSize=$PageSize" `
        -PlaceholderValues @{ PageSize = $PageSize } -RequireHttp200 -ValidateJsonMemberNames -PreserveJsonArray -OpaqueJsonProperty 'continuationToken' -ErrorAction Stop
    $page = $null
    $hasMorePages = $false
    if ($response -is [System.Management.Automation.PSCustomObject]) {
        $page = $response.PSObject.Properties['pageResult']
        if ($null -ne $response.PSObject.Properties['hasMorePages']) {
            $hasMorePages = ConvertFrom-PurviewBooleanValue $response.hasMorePages
        }
    }
    # A failed job can carry its own error text on an otherwise successful page.
    # Copy only the affected rows and their containers, preserving all other errors.
    if ($RedactFailedJobErrors -and $null -ne $page -and $page.Value -is [array]) {
        $rows = $null
        for ($index = 0; $index -lt $page.Value.Length; $index++) {
            $row = $page.Value[$index]
            $jobId = [guid]::Empty
            $requestId = [guid]::Empty
            if ($row -isnot [System.Management.Automation.PSCustomObject] -or
                $row.errorMessage -isnot [string] -or $row.status -isnot [string] -or
                -not [string]::Equals($row.status, 'Failed', [StringComparison]::Ordinal) -or
                $row.jobId -isnot [string] -or -not [guid]::TryParse($row.jobId, [ref]$jobId) -or $jobId -eq [guid]::Empty -or
                $row.requestId -isnot [string] -or -not [guid]::TryParse($row.requestId, [ref]$requestId) -or $requestId -eq [guid]::Empty) {
                continue
            }
            $rows ??= $page.Value.Clone()
            $rows[$index] = $row.PSObject.Copy()
            $rows[$index].errorMessage = $null
        }
        if ($null -ne $rows) {
            $response = $response.PSObject.Copy()
            $page = $response.PSObject.Properties['pageResult']
            $page.Value = $rows
        }
    }
    if ($null -eq $page -or ($null -ne $page.Value -and $page.Value -isnot [array]) -or
        ($null -ne $response.continuationToken -and $response.continuationToken -isnot [string]) -or
        $null -eq $hasMorePages -or
        ($hasMorePages -and [string]::IsNullOrWhiteSpace($response.continuationToken)) -or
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
