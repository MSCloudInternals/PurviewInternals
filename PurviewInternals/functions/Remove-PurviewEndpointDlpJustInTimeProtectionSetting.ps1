function Remove-PurviewEndpointDlpJustInTimeProtectionSetting {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP just-in-time protection setting from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpJustInTimeProtectionSetting -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP just-in-time protection setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$PassThru
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $currentSetting = Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    if ($currentSetting.Status -eq 'NotConfigured' -or $currentSetting.Status -eq 'PendingDeletion') {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    $identity = if (-not [string]::IsNullOrWhiteSpace($currentSetting.Identity)) {
        $currentSetting.Identity
    }
    elseif (-not [string]::IsNullOrWhiteSpace($currentSetting.Name)) {
        $currentSetting.Name
    }
    else {
        'Jit'
    }

    if ($PSCmdlet.ShouldProcess('endpoint DLP just-in-time protection', 'Remove Purview endpoint DLP just-in-time protection')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-JitConfiguration' -RejectionErrorId 'PurviewAdminCommandRejected' -RefererPath '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters @{ Identity = $identity } -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
