function Get-PurviewDlpAlertAggregationSetting {
    <#
    .SYNOPSIS
    Gets DLP alert aggregation settings from Purview.

    .EXAMPLE
    Get-PurviewDlpAlertAggregationSetting | Select-Object Enabled, AggregationWindowMinutes

    Checks whether related alerts are grouped and shows the grouping interval.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/datalossprevention?settingid=UserbasedAggregation' -ClientPage 'settings_appview@scc-runtime' -ClientPackageVersion '1.1.722.14'
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $record = $state.Record

    $enabled = ConvertFrom-PurviewBooleanValue $record.IsUserBaseDlpAlertAggregationEnabled

    return [pscustomobject][ordered]@{
        Enabled                  = $enabled
        AggregationWindowMinutes = ConvertFrom-PurviewIntegerValue $record.AggregationTimeWindowForDlpAlerts
        Description              = if ($null -eq $enabled) {
            $null
        }
        elseif ($enabled) {
            'DLP alerts are aggregated per user before new alerts are raised.'
        }
        else {
            'DLP alerts are not aggregated per user before new alerts are raised.'
        }
        Raw                      = $record
    }
}
