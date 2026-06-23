function Set-PurviewDlpAlertAggregationSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    $currentSetting = Get-PurviewDlpAlertAggregationSetting -TenantId $TenantId
    $desiredWindow = if ($Enabled) {
        if ($currentSetting.AggregationWindowMinutes) {
            [int]$currentSetting.AggregationWindowMinutes
        }
        else {
            15
        }
    }
    else {
        $null
    }

    if ($currentSetting.Enabled -eq $Enabled -and ($Enabled -eq $false -or $currentSetting.AggregationWindowMinutes -eq $desiredWindow)) {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    $parameters = [ordered]@{
        IsUserBaseDlpAlertAggregationEnabled = $Enabled
    }

    if ($Enabled) {
        $parameters['AggregationTimeWindowForDlpAlerts'] = [string]$desiredWindow
    }

    if ($PSCmdlet.ShouldProcess('DLP alert aggregation', 'Update Purview DLP alert aggregation by user setting')) {
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=UserbasedAggregation' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewDlpAlertAggregationSetting -TenantId $TenantId
    }
}
