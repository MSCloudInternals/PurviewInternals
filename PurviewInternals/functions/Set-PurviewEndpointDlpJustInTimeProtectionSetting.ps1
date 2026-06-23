function Set-PurviewEndpointDlpJustInTimeProtectionSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [bool]$Enabled,

        [string]$TenantId,

        [switch]$PassThru
    )

    $currentSetting = Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
    if ($currentSetting.Enabled -eq $Enabled) {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    if ($Enabled -and $currentSetting.Status -eq 'PendingDeletion') {
        throw 'Endpoint DLP just-in-time protection is currently pending deletion. Wait for backend cleanup to finish before enabling it again.'
    }

    $refererPath = '/settings/application-settings/datalossprevention?settingid=JustInTimeProtectionSettings'
    $clientPage = 'settings_appview@scc-runtime'
    $additionalHeaders = @{ 'x-servicetype' = 'Ucc' }

    if ($Enabled) {
        $parameters = [ordered]@{
            Name                = 'Jit'
            Mode                = 'Enable'
            EndpointDlpLocation = @('All')
            EndpointConfig      = (@{
                JitFallbackAction              = 'Allow'
                IsJitCustomNotificationEnabled = $false
            } | ConvertTo-Json -Compress)
        }

        if ($PSCmdlet.ShouldProcess('endpoint DLP just-in-time protection', 'Enable Purview endpoint DLP just-in-time protection')) {
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'New-JitConfiguration' -RefererPath $refererPath -ClientPage $clientPage -TenantId $TenantId -Parameters $parameters -AdditionalHeaders $additionalHeaders
        }
    }
    else {
        $identity = if (-not [string]::IsNullOrWhiteSpace($currentSetting.Identity)) {
            $currentSetting.Identity
        }
        elseif (-not [string]::IsNullOrWhiteSpace($currentSetting.Name)) {
            $currentSetting.Name
        }
        else {
            'Jit'
        }

        $parameters = [ordered]@{
            Identity = $identity
            Mode     = 'Disable'
        }

        if ($PSCmdlet.ShouldProcess('endpoint DLP just-in-time protection', 'Disable Purview endpoint DLP just-in-time protection')) {
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-JitConfiguration' -RefererPath $refererPath -ClientPage $clientPage -TenantId $TenantId -Parameters $parameters -AdditionalHeaders $additionalHeaders
        }
    }

    if ($PassThru) {
        return Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
    }
}
