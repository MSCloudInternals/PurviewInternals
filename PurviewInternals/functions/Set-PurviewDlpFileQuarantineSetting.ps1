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

    $currentSetting = Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId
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
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=FileQuarantine' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId
    }
}
