function Set-PurviewEndpointDlpEvidenceCollectionSetting {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [bool]$Enabled,

        [ValidateSet(7, 30, 60)]
        [int]$RetentionDays,

        [string]$TenantId,

        [switch]$PassThru
    )

    if (-not $PSBoundParameters.ContainsKey('Enabled') -and -not $PSBoundParameters.ContainsKey('RetentionDays')) {
        throw 'Specify at least one evidence collection setting to update.'
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -AllowSingletonEndpointDlpSettings
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)
    # The shared parser can convert ISO strings to dates. Recover the original
    # text from this same snapshot, following the PSWS-first source selection.
    $rawRows = $state.Record.EndpointDlpGlobalSettingsPsws
    $usePsws = $null -ne $rawRows -and @($rawRows).Count -gt 0
    if (-not $usePsws) {
        $rawRows = $existingSettings
        $legacy = $state.Record.EndpointDlpGlobalSettings
        if ($legacy -is [string] -and -not [string]::IsNullOrWhiteSpace($legacy)) {
            $rawRows = ConvertFrom-Json -InputObject $legacy -NoEnumerate -DateKind String -ErrorAction Stop
        }
    }
    # Normalize singleton containers only after the shared reader accepts them.
    $rawRows = @($rawRows)
    $alignmentError = 'Cannot match the endpoint DLP settings to their original rows.'
    if ($rawRows.Count -ne $existingSettings.Count) {
        throw $alignmentError
    }

    $wireRows = @()
    $settingName = 'EvidenceStoreSettings'
    $updateEnabled = $PSBoundParameters.ContainsKey('Enabled')
    $updateRetention = $PSBoundParameters.ContainsKey('RetentionDays')
    $currentValueRecord = $null

    for ($index = 0; $index -lt $existingSettings.Count; $index++) {
        $rawRow = $rawRows[$index]
        $setting = $rawRow
        # Only PSWS encodes individual rows. A one-element array can match
        # the decoded count even when the shared reader flattened it.
        if ($usePsws -and $rawRow -is [string] -and $rawRow.TrimStart().StartsWith('{')) {
            $setting = ConvertFrom-Json -InputObject $rawRow -NoEnumerate -DateKind String -ErrorAction Stop
        }
        if ($setting -isnot [System.Management.Automation.PSCustomObject] -or
            $setting.Setting -cne $existingSettings[$index].Setting) {
            throw $alignmentError
        }
        if ($setting.Setting -ne $settingName) {
            # The shared PSWS serializer decodes JSON-looking Value strings.
            if ($rawRow -is [string]) {
                $wireRows += $rawRow
            }
            else {
                $wireRows += ConvertTo-Json -InputObject $setting -Depth 100 -Compress
            }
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
        $wireRows += ConvertTo-Json -InputObject $updatedSetting -Depth 100 -Compress
    }

    if ($null -eq $currentValueRecord) {
        $updatedSetting = [ordered]@{
            Value   = [pscustomobject][ordered]@{
                FileEvidenceIsEnabled = if ($updateEnabled) { $Enabled }
                NumberOfDaysToRetain  = if ($updateRetention) { $RetentionDays }
            }
            Setting = $settingName
        }
        $wireRows += ConvertTo-Json -InputObject $updatedSetting -Depth 100 -Compress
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
    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @()
    $parameters.EndpointDlpGlobalSettingsPsws = $wireRows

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
