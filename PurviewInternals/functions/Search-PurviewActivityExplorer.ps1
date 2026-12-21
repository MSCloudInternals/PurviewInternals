function Search-PurviewActivityExplorer {
    <#
    .SYNOPSIS
    Searches one page of Purview Activity Explorer records.

    .DESCRIPTION
    Emits individual activity records by default. Use AsPage to receive one
    object with Records, HasMorePages, and NextPageParameters.

    .PARAMETER StartTime
    Start of the search window. Defaults to one day before the resolved EndTime.

    .PARAMETER EndTime
    End of the search window. Defaults to the current UTC time.

    .PARAMETER WaterMark
    Opaque cursor from a previous response. For manual paging, reuse the same
    tenant, start time, end time, and page size. AsPage supplies these parameters.

    .PARAMETER AsPage
    Returns a page object. Splat NextPageParameters into this command for the
    next page. The parameters preserve the resolved UTC window, including
    defaulted times, and are null when the service indicates the last page.

    .EXAMPLE
    $page = Search-PurviewActivityExplorer -AsPage
    if ($page.HasMorePages) {
        $next = $page.NextPageParameters
        $page = Search-PurviewActivityExplorer @next
    }
    #>
    [CmdletBinding()]
    [OutputType([object[]], [pscustomobject])]
    param(
        [datetime]$StartTime,

        [datetime]$EndTime,

        [ValidateRange(1, 500)]
        [int]$PageSize = 100,

        [string]$WaterMark,

        [string]$TenantId,

        [switch]$AsPage
    )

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

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/datalossprevention/activityexplorer' -ClientPage 'datalosspreventionactivityexplorer@mip'
    $headers['x-featurename'] = 'MIPActivityExplorer'
    $resolvedTenantId = if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
        $TenantId
    }
    elseif ($script:purviewPortalConnection -and $script:purviewPortalConnection.PSObject.Properties['TenantId']) {
        [string]$script:purviewPortalConnection.TenantId
    }
    else {
        $null
    }

    if ([string]::IsNullOrWhiteSpace($resolvedTenantId)) {
        throw 'No Purview tenant ID is available. Run Connect-PurviewPortal first or provide -TenantId.'
    }

    $path = '/apiproxy/di/search/LabelAnalyticsActivityData?tenantid={0}&startTime={1}&endTime={2}&StoreType=DataInsightsKusto' -f [uri]::EscapeDataString($resolvedTenantId), [uri]::EscapeDataString($resolvedStartTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)), [uri]::EscapeDataString($resolvedEndTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture))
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
        WaterMark   = if ($PSBoundParameters.ContainsKey('WaterMark')) { $WaterMark } else { '' }
    }
    $bodyJson = ConvertTo-Json -InputObject $body -Depth 10 -Compress
    $response = Invoke-PurviewPageRequest -Method Post -Path $path -Headers $headers -Body $bodyJson -ContentType 'text/plain' -PreserveJsonArray -PreserveJsonDateStrings

    if ($response -is [pscustomobject] -and $response.ErrorData.ErrorMessage) {
        throw 'Activity Explorer search is unavailable.'
    }

    if ($response -is [array] -or $response -isnot [pscustomobject] -or
        $response.LastPage -isnot [bool] -or $response.ResultData -isnot [array]) {
        throw 'Activity Explorer did not return a usable page with LastPage and ResultData.'
    }

    if (-not $response.LastPage -and ($response.WaterMark -isnot [string] -or [string]::IsNullOrWhiteSpace($response.WaterMark))) {
        throw 'Activity Explorer indicated another page but did not return a usable WaterMark.'
    }

    $records = @(foreach ($item in $response.ResultData) {
        $record = ConvertFrom-PurviewJsonValue -Value $item

        [pscustomobject][ordered]@{
            RecordIdentity     = if ($record.PSObject.Properties.Name -contains 'RecordIdentity') { [string]$record.RecordIdentity } else { $null }
            Activity           = if ($record.PSObject.Properties.Name -contains 'Activity') { [string]$record.Activity } else { $null }
            ActivityId         = if ($record.PSObject.Properties.Name -contains 'ActivityId') { [string]$record.ActivityId } else { $null }
            Happened           = if ($record.PSObject.Properties.Name -contains 'Happened' -and -not [string]::IsNullOrWhiteSpace([string]$record.Happened)) { [datetime]$record.Happened } else { $null }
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
            JitTriggered       = if ($record.PSObject.Properties.Name -contains 'JitTriggered') { [bool]$record.JitTriggered } else { $false }
            AssociatedAdminUnits = if ($record.PSObject.Properties.Name -contains 'AssociatedAdminUnits') { @($record.AssociatedAdminUnits) } else { @() }
            Raw                = $record
        }
    })

    if (-not $AsPage) {
        return $records
    }

    $nextPageParameters = $null
    if (-not $response.LastPage) {
        $nextPageParameters = @{
            StartTime = $resolvedStartTime
            EndTime   = $resolvedEndTime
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
