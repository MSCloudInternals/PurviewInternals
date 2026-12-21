function Set-PurviewDlpAlertAggregationSetting {
    <#
    .SYNOPSIS
    Sets the Purview DLP alert aggregation behavior.

    .DESCRIPTION
    Reads the current setting before deciding whether a change is needed,
    including when you preview the change with WhatIf.

    .PARAMETER PassThru
    Returns the observed setting. With WhatIf, this is the current setting.
    When the requested setting is already in effect, returns the initial read
    and skips the write.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $currentSetting = Get-PurviewDlpAlertAggregationSetting -TenantId $TenantId
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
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
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=UserbasedAggregation' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            return Get-PurviewDlpAlertAggregationSetting -TenantId $TenantId
        }
    }
}
