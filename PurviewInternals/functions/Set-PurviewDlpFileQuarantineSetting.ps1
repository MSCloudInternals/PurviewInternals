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
    $headers = Get-PurviewFileQuarantinePageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $currentSetting = ConvertTo-PurviewDlpFileQuarantineSetting -Record $state.Record
    $desiredMessage = if ($PSBoundParameters.ContainsKey('Message')) { $Message } else { $currentSetting.Message }

    if ($currentSetting.Location -eq $Location -and [string]$currentSetting.Message -ceq [string]$desiredMessage) {
        if ($PassThru) {
            return $currentSetting
        }

        return
    }

    if ($PSCmdlet.ShouldProcess($Location, 'Update Purview DLP file quarantine setting')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state
        if (-not $parameters.ContainsKey('ConcurrencyToken')) {
            $ErrorActionPreference = 'Stop'
            throw 'Purview PolicyConfig did not provide the concurrency token required for a file quarantine update.'
        }
        $parameters.SpoQuarantineLocation = $Location
        $parameters.SpoQuarantineText = [string]$desiredMessage
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=FileQuarantine' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        # InvokeCommand can acknowledge the write while leaving the setting unchanged.
        $savedSetting = $null
        try {
            $savedSetting = Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId -ErrorAction Stop
        }
        catch {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            if ($_.FullyQualifiedErrorId -like 'PurviewPortalDisconnected*') {
                throw
            }
        }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        if ($null -eq $savedSetting -or $savedSetting.Location -ne $Location -or [string]$savedSetting.Message -cne [string]$desiredMessage) {
            $exception = [System.InvalidOperationException]::new('Purview readback could not confirm the requested file quarantine setting. Check the setting in Purview before retrying.')
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $exception, 'PurviewFileQuarantineWriteUnconfirmed', [System.Management.Automation.ErrorCategory]::InvalidResult, $null
            )
            $ErrorActionPreference = 'Stop'
            throw $errorRecord
        }

        if ($PassThru) {
            return $savedSetting
        }
        return
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        return Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId
    }
}
