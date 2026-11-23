function Set-PurviewDlpFileQuarantineSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Location,

        [string]$Message,

        [string]$TenantId,

        [switch]$PassThru
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $currentSetting = Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $desiredMessage = if ($PSBoundParameters.ContainsKey('Message')) { $Message } else { $currentSetting.Message }

    if ($currentSetting.Location -eq $Location -and [string]$currentSetting.Message -eq [string]$desiredMessage) {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    $parameters = [ordered]@{
        SpoQuarantineLocation = $Location
        SpoQuarantineText     = if ($null -ne $desiredMessage) { [string]$desiredMessage } else { '' }
    }

    if ($PSCmdlet.ShouldProcess($Location, 'Update Purview DLP file quarantine setting')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=FileQuarantine' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        return Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId
    }
}
