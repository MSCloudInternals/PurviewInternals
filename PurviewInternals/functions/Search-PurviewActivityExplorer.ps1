function Search-PurviewActivityExplorer {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [datetime]$StartTime,

        [datetime]$EndTime,

        [ValidateRange(1, 500)]
        [int]$PageSize = 100,

        [string]$WaterMark,

        [string]$TenantId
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

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/datalossprevention?settingid=AnalyticsSettings' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14'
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
    $response = Invoke-PurviewPageRequest -Method Post -Path $path -Headers $headers -Body @{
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

    if ($response.ErrorData.ErrorMessage) {
        throw "Activity Explorer search is unavailable. $($response.ErrorData.ErrorMessage)"
    }

    $records = foreach ($item in @($response.ResultData)) {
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
    }

    return @($records)
}
