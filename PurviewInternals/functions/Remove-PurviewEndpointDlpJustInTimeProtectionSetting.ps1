function Remove-PurviewEndpointDlpJustInTimeProtectionSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [switch]$PassThru
    )

    $currentSetting = Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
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
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Remove-JitConfiguration' -RefererPath '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters @{ Identity = $identity } -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
    }
}
