function Set-PurviewEndpointDlpEvidenceCollectionSetting {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP evidence collection setting in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpEvidenceCollectionSetting -RetentionDays 30 -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP evidence collection setting.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[bool]]$Enabled,

        [Parameter(ValueFromPipelineByPropertyName)]
        [Nullable[int]]$RetentionDays,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        # PowerShell retains previously bound keys after restoring pipeline parameter values.
        $explicitParameters = @($PSBoundParameters.Keys)
        $pipelineParameters = @('Enabled', 'RetentionDays') | Where-Object { $_ -notin $explicitParameters }
    }

    process {
        $boundParameters = @{} + $PSBoundParameters
        foreach ($parameter in $pipelineParameters) {
            $null = $PSBoundParameters.Remove($parameter)
        }

        foreach ($parameter in 'Enabled', 'RetentionDays') {
            if ($null -eq $boundParameters[$parameter]) {
                $boundParameters.Remove($parameter)
            }
        }

        if (-not $boundParameters.ContainsKey('Enabled') -and -not $boundParameters.ContainsKey('RetentionDays')) {
            throw 'Specify at least one evidence collection setting to update.'
        }

        if ($boundParameters.ContainsKey('RetentionDays') -and $RetentionDays -notin 7, 30, 60) {
            throw 'RetentionDays must be one of 7, 30, 60.'
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -AllowSingletonEndpointDlpSettings
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)
        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $settingName = 'EvidenceStoreSettings'
        $updateEnabled = $boundParameters.ContainsKey('Enabled')
        $updateRetention = $boundParameters.ContainsKey('RetentionDays')
        $currentValueRecord = $null

        foreach ($setting in $existingSettings) {
            if ($setting.Setting -ne $settingName) {
                $updatedSettings.Add($setting)
                continue
            }

            if ($null -ne $currentValueRecord) {
                throw 'PolicyConfig contains multiple EvidenceStoreSettings records.'
            }

            $currentValueRecord = $setting.Value
            if ($currentValueRecord -is [string]) {
                try {
                    # Keep singleton arrays intact so they cannot pass the object check.
                    $currentValueRecord = ConvertFrom-Json -InputObject $currentValueRecord -NoEnumerate -DateKind String -ErrorAction Stop
                }
                catch {
                    Remove-PurviewRequestErrorRecord -Record $_
                    throw 'EvidenceStoreSettings contains invalid JSON in its Value.'
                }
            }
            if ($currentValueRecord -isnot [System.Management.Automation.PSCustomObject]) {
                throw 'EvidenceStoreSettings Value must be a JSON object.'
            }

            $updatedSetting = [ordered]@{}
            foreach ($property in $setting.PSObject.Properties) {
                $updatedSetting[$property.Name] = $property.Value
            }
            $value = [ordered]@{}
            foreach ($property in $currentValueRecord.PSObject.Properties) {
                $value[$property.Name] = $property.Value
            }
            if ($updateEnabled) {
                $value['FileEvidenceIsEnabled'] = $Enabled
            }
            if ($updateRetention) {
                $value['NumberOfDaysToRetain'] = $RetentionDays
            }

            $updatedSetting['Value'] = [pscustomobject]$value
            $updatedSettings.Add([pscustomobject]$updatedSetting)
        }

        if ($null -eq $currentValueRecord) {
            $updatedSetting = [ordered]@{
                Value   = [pscustomobject][ordered]@{
                    FileEvidenceIsEnabled = if ($updateEnabled) { $Enabled }
                    NumberOfDaysToRetain  = if ($updateRetention) { $RetentionDays }
                }
                Setting = $settingName
            }
            $updatedSettings.Add([pscustomobject]$updatedSetting)
        }
        elseif ((-not $updateEnabled -or $currentValueRecord.FileEvidenceIsEnabled -eq $Enabled) -and
            (-not $updateRetention -or $currentValueRecord.NumberOfDaysToRetain -eq $RetentionDays)) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpEvidenceCollectionSetting -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        # Retain the shared write preflight and group/concurrency envelope.
        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess('EvidenceStoreSettings', 'Update Purview endpoint DLP evidence collection setting')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpEvidenceCollectionSetting -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
