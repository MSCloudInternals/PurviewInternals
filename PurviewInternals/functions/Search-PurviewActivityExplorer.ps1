function Search-PurviewActivityExplorer {
    <#
    .SYNOPSIS
    Searches Purview Activity Explorer records.

    .DESCRIPTION
    Emits individual activity records by default. Use AsPage to receive one
    object with Records, HasMorePages, and NextPageParameters. Use ActivitySummary
    or WorkloadSummary to count records without returning individual events.

    .PARAMETER StartTime
    Start of the search window. Defaults to one day before the resolved EndTime.

    .PARAMETER EndTime
    End of the search window. Defaults to the current UTC time.

    .PARAMETER PageSize
    Requested records per page, from 1 to 500. Defaults to 100.

    .PARAMETER TenantId
    Tenant to query. Defaults to the active connection's tenant.

    .PARAMETER WaterMark
    Opaque cursor from a previous response. For manual paging, reuse the same
    tenant, start time, end time, and page size. AsPage supplies these parameters.

    .PARAMETER AsPage
    Returns a page object. Splat NextPageParameters into this command for the
    next page. The parameters preserve the resolved UTC window, including
    defaulted times, and are null when the service indicates the last page.

    .PARAMETER WorkloadSummary
    Counts returned records by workload, including repeated identities. Returns
    one summary without event details or a continuation token. Reads one page
    by default. Check LimitReached before interpreting totals. Use separately
    from AsPage and ActivitySummary.

    .PARAMETER ActivitySummary
    Counts returned records by Activity label, including repeated identities.
    MissingActivityCount counts rows without a label. Returns one summary
    without event details or a cursor. The default is one page. Check LimitReached
    before interpreting counts. Labels may contain ASCII letters, digits, spaces,
    hyphens and underscores.
    Use separately from AsPage and WorkloadSummary.

    .PARAMETER MaxPages
    Sets a limit of 1 to 10 pages with AsPage or either summary. AsPage retains
    all records in order. PagesRead includes empty pages. LimitReached means continuation
    remains at the limit. NextPageParameters resumes one page. DuplicateRecordCount
    counts each repeat of a nonblank RecordIdentity using ordinal comparison
    within the batch. MissingIdentityCount includes absent, null, empty and
    whitespace-only identities. Object or array identities invalidate the batch.
    End of continuation does not guarantee source completeness.

    .EXAMPLE
    Search-PurviewActivityExplorer -AsPage -PageSize 50 -MaxPages 2

    .EXAMPLE
    $summary = Search-PurviewActivityExplorer -WorkloadSummary -MaxPages 5
    $summary.Workloads | Format-Table Workload, RecordCount

    .EXAMPLE
    $summary = Search-PurviewActivityExplorer -ActivitySummary -MaxPages 5
    $summary.Activities | Format-Table Activity, RecordCount

    .EXAMPLE
    $page = Search-PurviewActivityExplorer -AsPage
    if ($page.HasMorePages) {
        $next = $page.NextPageParameters
        $page = Search-PurviewActivityExplorer @next
    }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [datetime]$StartTime,

        [datetime]$EndTime,

        [ValidateRange(1, 500)]
        [int]$PageSize = 100,

        [string]$WaterMark,

        [string]$TenantId,

        [switch]$AsPage,

        [ValidateRange(1, 10)]
        [int]$MaxPages = 1,

        [switch]$WorkloadSummary,

        [switch]$ActivitySummary
    )

    function Assert-PurviewActivitySummaryPage {
        param($Response)

        # LastPage controls continuation. Only RecordCount describes this page.
        if ($null -ne $Response.IsTruncated -and -not [object]::Equals($Response.IsTruncated, $false)) {
            throw 'Truncated Activity Explorer page.'
        }
        $count = $Response.RecordCount
        if ($null -ne $count -and (($count -isnot [int] -and $count -isnot [long]) -or
            $count -notin -1, $Response.ResultData.Length)) {
            throw 'Inconsistent Activity Explorer record count.'
        }
        $code = $Response.ResultCode
        if ($null -ne $code) {
            if ($code -isnot [string] -and $code -isnot [int] -and $code -isnot [long]) {
                throw 'Invalid Activity Explorer result code.'
            }
            $emptyPage = [string]$code -ceq '204' -and $Response.LastPage -and $Response.ResultData.Length -eq 0
            if (-not $emptyPage -and [string]$code -cnotin '200', 'Success') {
                throw 'Unexpected Activity Explorer result code.'
            }
        }
        if ($null -ne $Response.ResultStatus -and -not [object]::Equals($Response.ResultStatus, 'Success')) {
            throw 'Unexpected Activity Explorer result status.'
        }
    }

    function Get-PurviewActivityExplorerPage {
        param(
            [datetime]$StartTime,
            [datetime]$EndTime,
            [int]$PageSize,
            [string]$TenantId,
            [string]$WaterMark,
            [hashtable]$ConnectionGuard,
            [string]$SummaryField
        )

        $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/datalossprevention/activityexplorer' -ClientPage 'datalosspreventionactivityexplorer@mip'
        $headers['x-featurename'] = 'MIPActivityExplorer'
        if ($ConnectionGuard) {
            Assert-PurviewConnectionNotDisconnected @ConnectionGuard
        }
        $resolvedTenantId = Resolve-PurviewSessionTenantId -TenantId $TenantId

        if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
            throw 'No Purview tenant ID is available. Run Connect-PurviewPortal first or provide -TenantId.'
        }

        $path = '/apiproxy/di/search/LabelAnalyticsActivityData?tenantid={0}&startTime={1}&endTime={2}&StoreType=DataInsightsKusto' -f [uri]::EscapeDataString($resolvedTenantId), [uri]::EscapeDataString($StartTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)), [uri]::EscapeDataString($EndTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture))
        $body = @{
            QueryFilter = @{
                Filter = @{
                    Name      = 'Activity'
                    Value     = 'Any'
                    ValueType = 'string'
                    Op        = 'eq'
                }
            }
            SortBy      = @(
                @{
                    key   = 'CreationTime'
                    value = 'Descending'
                }
            )
            PageSize    = $PageSize
            WaterMark   = $WaterMark
        }
        $summaryOnly = -not [string]::IsNullOrEmpty($SummaryField)
        $bodyJson = ConvertTo-Json -InputObject $body -Depth 10 -Compress
        $response = Invoke-PurviewPageRequest -Method Post -Path $path -Headers $headers -Body $bodyJson -ContentType 'text/plain' -PreserveJsonArray -PreserveJsonDateStrings -RequireHttp200:$summaryOnly -ValidateJsonMemberNames:$summaryOnly

        if (Test-PurviewComplianceAdminError -Response $response) {
            throw 'Activity Explorer search is unavailable.'
        }

        if ($response -is [array] -or $response -isnot [pscustomobject] -or
            $response.LastPage -isnot [bool] -or $response.ResultData -isnot [array]) {
            throw 'Activity Explorer did not return a usable page with LastPage and ResultData.'
        }

        if ($summaryOnly) { Assert-PurviewActivitySummaryPage -Response $response }

        if (-not $response.LastPage -and ($response.WaterMark -isnot [string] -or [string]::IsNullOrWhiteSpace($response.WaterMark))) {
            throw 'Activity Explorer indicated another page but did not return a usable WaterMark.'
        }

        if ($ConnectionGuard -and $response.ResultData.Length -gt $PageSize) {
            throw 'Activity Explorer exceeded the requested page size.'
        }

        $records = @(foreach ($item in $response.ResultData) {
            $record = $item
            if ($item -is [string]) {
                $record = ConvertFrom-PurviewComplianceEnvelopeJson -Value $item -PreserveJsonDateStrings
            }
            if ($ConnectionGuard) {
                # Validate before PowerShell can enumerate singleton arrays or stringify identities.
                if ($record.psobject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
                    throw 'Activity Explorer returned an invalid record.'
                }
                $identity = $record.RecordIdentity
                if ($identity -is [array] -or $identity -is [System.Collections.IDictionary] -or
                    $identity.psobject.BaseObject -is [System.Management.Automation.PSCustomObject]) {
                    throw 'Activity Explorer returned a non-scalar record identity.'
                }
            }
            elseif ($record -is [array]) {
                # Preserve the original single-page pipeline's array enumeration.
                $record = $($record)
            }

            if ($summaryOnly) {
                $label = $record.$SummaryField
                if ($null -ne $label -and ($label -isnot [string] -or $label -cnotmatch '\A[A-Za-z0-9 _-]*\z')) {
                    throw 'Invalid Activity Explorer summary label.'
                }
                [pscustomobject]@{ RecordIdentity = $identity; Label = $label }
                continue
            }

            [pscustomobject][ordered]@{
                RecordIdentity     = if ($record.PSObject.Properties.Name -contains 'RecordIdentity') { [string]$record.RecordIdentity } else { $null }
                Activity           = if ($record.PSObject.Properties.Name -contains 'Activity') { [string]$record.Activity } else { $null }
                ActivityId         = if ($record.PSObject.Properties.Name -contains 'ActivityId') { [string]$record.ActivityId } else { $null }
                Happened           = ConvertFrom-PurviewDateTimeValue $record.Happened
                User               = if ($record.PSObject.Properties.Name -contains 'User') { [string]$record.User } else { $null }
                Workload           = if ($record.PSObject.Properties.Name -contains 'Workload') { [string]$record.Workload } else { $null }
                ItemName           = if ($record.PSObject.Properties.Name -contains 'ItemName') { [string]$record.ItemName } else { $null }
                FilePath           = if ($record.PSObject.Properties.Name -contains 'FilePath') { [string]$record.FilePath } else { $null }
                TargetFilePath     = if ($record.PSObject.Properties.Name -contains 'TargetFilePath') { [string]$record.TargetFilePath } else { $null }
                FileExtension      = if ($record.PSObject.Properties.Name -contains 'FileExtension') { [string]$record.FileExtension } else { $null }
                FileType           = if ($record.PSObject.Properties.Name -contains 'FileType') { [string]$record.FileType } else { $null }
                Platform           = if ($record.PSObject.Properties.Name -contains 'Platform') { [string]$record.Platform } else { $null }
                DeviceName         = if ($record.PSObject.Properties.Name -contains 'DeviceName') { [string]$record.DeviceName } else { $null }
                Application        = if ($record.PSObject.Properties.Name -contains 'Application') { [string]$record.Application } else { $null }
                EnforcementMode    = if ($record.PSObject.Properties.Name -contains 'EnforcementMode') { [string]$record.EnforcementMode } else { $null }
                JitTriggered       = $true -eq (ConvertFrom-PurviewBooleanValue $record.JitTriggered)
                AssociatedAdminUnits = if ($record.PSObject.Properties.Name -contains 'AssociatedAdminUnits') { @($record.AssociatedAdminUnits) } else { @() }
                Raw                = $record
            }
        })

        $nextPageParameters = $null
        if (-not $response.LastPage) {
            $nextPageParameters = @{
                StartTime = $StartTime
                EndTime   = $EndTime
                PageSize  = $PageSize
                WaterMark = $response.WaterMark
                TenantId  = $resolvedTenantId
                AsPage    = $true
            }
        }

        [pscustomobject]@{
            Records            = $records
            HasMorePages       = -not $response.LastPage
            NextPageParameters = $nextPageParameters
        }
    }

    $summaryField = if ($ActivitySummary) { 'Activity' } elseif ($WorkloadSummary) { 'Workload' }
    if (($WorkloadSummary -and $ActivitySummary) -or ($AsPage -and $summaryField)) {
        throw 'Use only one of -AsPage, -WorkloadSummary or -ActivitySummary.'
    }
    $bounded = $PSBoundParameters.ContainsKey('MaxPages') -or $summaryField
    if ($bounded -and -not $AsPage -and -not $summaryField) {
        throw 'MaxPages requires -AsPage, -WorkloadSummary or -ActivitySummary.'
    }

    $resolvedEndTime = if ($PSBoundParameters.ContainsKey('EndTime')) {
        $EndTime.ToUniversalTime()
    }
    else {
        [datetime]::UtcNow
    }

    $resolvedStartTime = if ($PSBoundParameters.ContainsKey('StartTime')) {
        $StartTime.ToUniversalTime()
    }
    else {
        $resolvedEndTime.AddDays(-1)
    }

    if ($resolvedStartTime -gt $resolvedEndTime) {
        throw 'StartTime must be less than or equal to EndTime.'
    }

    $query = @{
        StartTime = $resolvedStartTime
        EndTime   = $resolvedEndTime
        PageSize  = $PageSize
        TenantId  = $TenantId
        WaterMark = $WaterMark
    }
    if (-not $bounded) {
        $page = Get-PurviewActivityExplorerPage @query
        if ($AsPage) { return $page }
        return $page.Records
    }

    $ErrorActionPreference = 'Stop'
    $guard = Get-PurviewComplianceConnectionGuard -TrackActiveTenant
    $cursors = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $null = $cursors.Add($WaterMark)
    $identities = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if ($summaryField) {
        $counts = [Collections.Generic.Dictionary[string,int]]::new([StringComparer]::OrdinalIgnoreCase)
        $unassigned = $total = 0
    }
    else { $records = [System.Collections.Generic.List[object]]::new() }
    $duplicates = $missing = $pagesRead = 0
    do {
        Assert-PurviewConnectionNotDisconnected @guard
        try {
            $page = Get-PurviewActivityExplorerPage @query -ConnectionGuard $guard -SummaryField $summaryField
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            Assert-PurviewConnectionNotDisconnected @guard
            throw 'Activity Explorer could not read a usable page. No report was returned.'
        }
        Assert-PurviewConnectionNotDisconnected @guard -AfterDispatch
        $pagesRead++
        foreach ($record in $page.Records) {
            if ($summaryField) {
                $total++
                if ([string]::IsNullOrWhiteSpace($record.Label)) { $unassigned++ }
                else {
                    $null = $counts.TryAdd($record.Label, 0)
                    $counts[$record.Label]++
                }
            }
            else { $records.Add($record) }
            if ([string]::IsNullOrWhiteSpace($record.RecordIdentity)) {
                $missing++
            }
            elseif (-not $identities.Add($record.RecordIdentity)) {
                $duplicates++
            }
        }

        if (-not $page.HasMorePages) { break }
        $query.TenantId = $page.NextPageParameters.TenantId
        $query.WaterMark = $page.NextPageParameters.WaterMark
        if (-not $cursors.Add($query.WaterMark)) {
            throw 'Activity Explorer returned a repeated continuation cursor.'
        }
    } while ($pagesRead -lt $MaxPages)

    if ($summaryField) {
        $groups = @(foreach ($pair in $counts.GetEnumerator() | Sort-Object -Property @{ Expression = 'Value'; Descending = $true }, Key) {
            [pscustomobject]@{ $summaryField = $pair.Key; RecordCount = $pair.Value }
        })
        $groupProperty = if ($ActivitySummary) { 'Activities' } else { 'Workloads' }
        $missingProperty = "Missing$($summaryField)Count"
        return [pscustomobject]@{
            PSTypeName           = if ($ActivitySummary) { 'PurviewPortal.ActivitySummary' } else { 'PurviewPortal.ActivityWorkloadSummary' }
            StartTime            = $resolvedStartTime
            EndTime              = $resolvedEndTime
            PagesRead            = $pagesRead
            LimitReached         = $page.HasMorePages
            RecordCount          = $total
            $missingProperty     = $unassigned
            DuplicateRecordCount = $duplicates
            MissingIdentityCount = $missing
            $groupProperty       = $groups
        }
    }

    [pscustomobject]@{
        Records              = $records.ToArray()
        PagesRead            = $pagesRead
        HasMorePages         = $page.HasMorePages
        NextPageParameters   = $page.NextPageParameters
        LimitReached         = $page.HasMorePages -and $pagesRead -eq $MaxPages
        DuplicateRecordCount = $duplicates
        MissingIdentityCount = $missing
    }
}
