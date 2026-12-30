function Set-PurviewEndpointDlpJustInTimeProtectionSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP just-in-time protection setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpJustInTimeProtectionSetting -Enabled $true -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP just-in-time protection setting.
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
        $currentSetting = Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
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
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $null = Invoke-PurviewAdminApiCommand -CmdletName 'New-JitConfiguration' -RejectionErrorId 'PurviewAdminCommandRejected' -RefererPath $refererPath -ClientPage $clientPage -TenantId $TenantId -Parameters $parameters -AdditionalHeaders $additionalHeaders
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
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
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-JitConfiguration' -RejectionErrorId 'PurviewAdminCommandRejected' -RefererPath $refererPath -ClientPage $clientPage -TenantId $TenantId -Parameters $parameters -AdditionalHeaders $additionalHeaders
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            }
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpJustInTimeProtectionSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
