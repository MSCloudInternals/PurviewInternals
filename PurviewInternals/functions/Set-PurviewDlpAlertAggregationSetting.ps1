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

    .EXAMPLE
    Set-PurviewDlpAlertAggregationSetting -Enabled $true -WhatIf

    Previews the change to the DLP alert aggregation setting without writing changes.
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
        $currentWindow = ConvertFrom-PurviewIntegerValue $currentSetting.AggregationWindowMinutes
        $desiredWindow = if ($currentWindow) { $currentWindow } else { 15 }

        if ($currentSetting.Enabled -eq $Enabled -and ($Enabled -eq $false -or $currentWindow -eq $desiredWindow)) {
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
