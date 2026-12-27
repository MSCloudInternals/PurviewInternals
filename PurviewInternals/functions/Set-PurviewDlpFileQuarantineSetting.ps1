function Set-PurviewDlpFileQuarantineSetting {
    <#
    .SYNOPSIS
    Sets the Purview DLP file quarantine location and optional message.

    .DESCRIPTION
    Reads the current setting before deciding whether a change is needed.
    WhatIf previews the change and skips the write.

    .PARAMETER PassThru
    Returns the observed setting. A preview returns the current setting.
    An unchanged request returns the initial read. After an approved write,
    this command returns the setting confirmed by readback.

    .EXAMPLE
    Set-PurviewDlpFileQuarantineSetting -Location 'https://example.sharepoint.com/sites/Quarantine' -WhatIf

    Previews the change to the DLP file quarantine setting without writing changes.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [ValidateNotNullOrEmpty()]
        [string]$Location,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Message,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        # PowerShell retains previously bound keys after restoring pipeline parameter values.
        $explicitParameters = @($PSBoundParameters.Keys)
        $pipelineParameters = @('Message') | Where-Object { $_ -notin $explicitParameters }
    }

    process {
        $boundParameters = @{} + $PSBoundParameters
        foreach ($parameter in $pipelineParameters) {
            $null = $PSBoundParameters.Remove($parameter)
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'FileQuarantine' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $currentSetting = ConvertTo-PurviewDlpFileQuarantineSetting -Record $state.Record
        $desiredMessage = if ($boundParameters.ContainsKey('Message') -and ('Message' -in $explicitParameters -or $null -ne $_.Message)) {
            $Message
        }
        else {
            $currentSetting.Message
        }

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

            $savedSetting = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'file quarantine setting' -ErrorId 'PurviewFileQuarantineWriteUnconfirmed' -Read {
                Get-PurviewDlpFileQuarantineSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                $null -ne $actual -and $actual.Location -eq $Location -and [string]$actual.Message -ceq [string]$desiredMessage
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
}
