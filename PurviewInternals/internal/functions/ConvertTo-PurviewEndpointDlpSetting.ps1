function ConvertTo-PurviewEndpointDlpSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$State
    )

    $settings = @($state.EndpointDlpSettings | Where-Object { $_.PSObject.Properties.Name -contains 'Setting' -and -not [string]::IsNullOrWhiteSpace([string]$_.Setting) })
    $settingsByName = [ordered]@{}

    foreach ($setting in $settings) {
        $settingName = [string]$setting.Setting
        if (-not $settingsByName.Contains($settingName)) {
            $settingsByName[$settingName] = @()
        }

        $normalizedValue = $setting.Value
        if ($normalizedValue -is [string] -and $settingName -notin 'PathExclusion', 'MacPathExclusion', 'UnallowedApp', 'UnallowedBrowser') {
            $numericValue = 0
            if ($normalizedValue -match '^(true|false)$') {
                $normalizedValue = [bool]::Parse($normalizedValue)
            }
            elseif ($settingName -in 'DailyBandwidthLimitInMB', 'TraceFolderSizeLimitInMB', 'TraceFileRetentionInDays' -and
                [int]::TryParse($normalizedValue, [ref]$numericValue)) {
                $normalizedValue = $numericValue
            }
            elseif ($normalizedValue -match '^-?\d+$') {
                $normalizedValue = [int]$normalizedValue
            }
            else {
                $normalizedValue = ConvertFrom-PurviewJsonValue -Value $normalizedValue
            }
        }

        $settingsByName[$settingName] += [pscustomobject][ordered]@{
            Setting    = $settingName
            Value      = $normalizedValue
            Executable = if ($setting.PSObject.Properties.Name -contains 'Executable') { [string]$setting.Executable } else { $null }
            Raw        = $setting
        }
    }

    $getSettingValues = {
        param(
            [string]$SettingName
        )

        if (-not $settingsByName.Contains($SettingName)) {
            return @()
        }

        return @($settingsByName[$SettingName] | ForEach-Object { $_.Value })
    }

    $getSingleSettingValue = {
        param(
            [string]$SettingName
        )

        $values = @(& $getSettingValues $SettingName)
        if ($values.Count -eq 0) {
            return $null
        }

        return $values[0]
    }

    $allSettings = @()
    foreach ($settingName in $settingsByName.Keys) {
        $allSettings += @($settingsByName[$settingName])
    }

    return [pscustomobject][ordered]@{
        SettingCount                     = $settingsByName.Keys.Count
        AdvancedClassificationEnabled    = & $getSingleSettingValue 'AdvancedClassificationEnabled'
        BandwidthLimitEnabled            = & $getSingleSettingValue 'BandwidthLimitEnabled'
        DailyBandwidthLimitInMb          = & $getSingleSettingValue 'DailyBandwidthLimitInMB'
        AuditFileActivityEnabled         = & $getSingleSettingValue 'AuditFileActivity'
        OnboardedServerSupportEnabled    = & $getSingleSettingValue 'serverDlpEnabled'
        BusinessJustificationModeId      = & $getSingleSettingValue 'CustomBusinessJustificationNotification'
        BusinessJustificationMode        = switch ([string](& $getSingleSettingValue 'CustomBusinessJustificationNotification')) {
            '1' { 'ShowDefaultOptionsAndCustomTextBox' }
            '2' { 'OnlyShowDefaultOptions' }
            '3' { 'OnlyShowCustomTextBox' }
            default { $null }
        }
        DefaultPathExclusionsEnabled     = & $getSingleSettingValue 'DefaultPathExclusionsEnabled'
        MacDefaultPathExclusionsEnabled  = & $getSingleSettingValue 'MacDefaultPathExclusionsEnabled'
        NetworkPathEnforcementEnabled    = & $getSingleSettingValue 'NetworkPathEnforcementEnabled'
        TraceEventMonitoringEnabled      = & $getSingleSettingValue 'TraceEventMonitoringEnabled'
        TraceFileRetentionInDays         = & $getSingleSettingValue 'TraceFileRetentionInDays'
        TraceFolderSizeLimitInMb         = & $getSingleSettingValue 'TraceFolderSizeLimitInMB'
        CloudAppMode                     = & $getSingleSettingValue 'CloudAppMode'
        CloudAppRestrictionList          = @(& $getSettingValues 'CloudAppRestrictionList')
        PathExclusions                   = @(& $getSettingValues 'PathExclusion')
        MacPathExclusions                = @(& $getSettingValues 'MacPathExclusion')
        UnallowedApps                    = @(foreach ($entry in $settingsByName['UnallowedApp']) {
            [pscustomobject][ordered]@{
                Name       = if (-not [string]::IsNullOrWhiteSpace([string]$entry.Value)) { [string]$entry.Value } else { $null }
                Executable = $entry.Executable
                Raw        = $entry.Raw
            }
        })
        UnallowedBrowsers                = @(foreach ($entry in $settingsByName['UnallowedBrowser']) {
            [pscustomobject][ordered]@{
                Name       = if (-not [string]::IsNullOrWhiteSpace([string]$entry.Value)) { [string]$entry.Value } else { $null }
                Executable = $entry.Executable
                Raw        = $entry.Raw
            }
        })
        EvidenceStoreSettings            = & $getSingleSettingValue 'EvidenceStoreSettings'
        EvidenceCollectionEnabled        = if (($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) -and ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings').FileEvidenceIsEnabled)) { [bool](& $getSingleSettingValue 'EvidenceStoreSettings').FileEvidenceIsEnabled } else { $null }
        EvidenceRetentionInDays          = if (($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) -and ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings').NumberOfDaysToRetain)) { [int](& $getSingleSettingValue 'EvidenceStoreSettings').NumberOfDaysToRetain } else { $null }
        EvidenceStoreType                = if ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) { [string](& $getSingleSettingValue 'EvidenceStoreSettings').Store } else { $null }
        EvidenceStorageAccounts          = if (($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) -and ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings').StorageAccounts)) { @((& $getSingleSettingValue 'EvidenceStoreSettings').StorageAccounts) } else { @() }
        Settings                         = @($allSettings)
        SettingsByName                   = $settingsByName
        Raw                              = $state.Record
    }
}
