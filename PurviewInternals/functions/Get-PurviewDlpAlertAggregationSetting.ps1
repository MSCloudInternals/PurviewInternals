function Get-PurviewDlpAlertAggregationSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/datalossprevention?settingid=UserbasedAggregation' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14'
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $record = $state.Record

    $enabled = [bool]$record.IsUserBaseDlpAlertAggregationEnabled
    $aggregationWindowMinutes = if ($null -ne $record.AggregationTimeWindowForDlpAlerts -and -not [string]::IsNullOrWhiteSpace([string]$record.AggregationTimeWindowForDlpAlerts)) {
        [int]$record.AggregationTimeWindowForDlpAlerts
    }
    else {
        $null
    }

    return [pscustomobject][ordered]@{
        Enabled                  = $enabled
        AggregationWindowMinutes = $aggregationWindowMinutes
        Description              = if ($enabled) {
            'DLP alerts are aggregated per user before new alerts are raised.'
        }
        else {
            'DLP alerts are not aggregated per user before new alerts are raised.'
        }
        Raw                      = $record
    }
}
