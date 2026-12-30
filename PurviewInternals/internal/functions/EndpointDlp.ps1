function ConvertFrom-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record,

        [switch]$AllowSingleton
    )

    $endpointSettings = [System.Collections.Generic.List[object]]::new()
    $originalPswsRows = [System.Collections.Generic.Dictionary[object, string]]::new([System.Collections.Generic.ReferenceEqualityComparer]::Instance)
    $hasUsableSettings = $false
    $unreadableSettings = 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
    $readJson = {
        param([string]$Json)
        try {
            ConvertFrom-Json -InputObject $Json -Depth 100 -NoEnumerate -DateKind String -ErrorAction Stop
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            throw $unreadableSettings
        }
    }
    $pswsProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettingsPsws']
    $fallbackProperty = $Record.PSObject.Properties['EndpointDlpGlobalSettings']
    if ($null -ne $pswsProperty -or $null -ne $fallbackProperty) {
        $pswsSettings = $pswsProperty.Value
        $fallbackSettings = $fallbackProperty.Value
        $usePsws = $null -ne $pswsSettings -and @($pswsSettings).Count -gt 0
        $settingsRows = $pswsSettings
        if (-not $usePsws) {
            if ($fallbackSettings -is [System.Collections.IList] -or ($AllowSingleton -and $fallbackSettings -is [pscustomobject])) {
                $settingsRows = $fallbackSettings
            }
            elseif ($null -ne $fallbackSettings) {
                if ($fallbackSettings -isnot [string]) {
                    throw $unreadableSettings
                }
                if (-not [string]::IsNullOrWhiteSpace($fallbackSettings)) {
                    $json = $fallbackSettings.TrimStart()
                    if (-not ($json.StartsWith('[') -or ($AllowSingleton -and $json.StartsWith('{')))) {
                        throw $unreadableSettings
                    }
                    $settingsRows = & $readJson $fallbackSettings
                }
            }
        }

        # Evidence collection also accepts a single settings object.
        if ($AllowSingleton -and ($settingsRows -is [pscustomobject] -or
            ($usePsws -and $settingsRows -is [string] -and $settingsRows.TrimStart().StartsWith('{')))) {
            $settingsRows = @($settingsRows)
        }

        if ($settingsRows -isnot [System.Collections.IList]) {
            throw $unreadableSettings
        }
        $hasUsableSettings = $settingsRows.Count -eq 0
        foreach ($sourceRow in $settingsRows) {
            $row = $sourceRow
            if ($usePsws -and $sourceRow -is [string] -and $sourceRow.TrimStart().StartsWith('{')) {
                $row = & $readJson $sourceRow
            }
            if ($row -isnot [pscustomobject]) {
                throw $unreadableSettings
            }

            # Native payloads can include empty object placeholders.
            $setting = $row.PSObject.Properties['Setting'].Value
            if (@($row.PSObject.Properties).Count -gt 0) {
                if ($setting -isnot [string] -or [string]::IsNullOrWhiteSpace($setting)) {
                    throw $unreadableSettings
                }
                if ($setting -in 'PathExclusion', 'MacPathExclusion' -and $row.Value -isnot [string]) {
                    throw $unreadableSettings
                }
                if ($setting -in 'UnallowedApp', 'UnallowedBrowser' -and
                    ($row.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Value) -or
                     $row.Executable -isnot [string] -or [string]::IsNullOrWhiteSpace($row.Executable))) {
                    throw $unreadableSettings
                }
                $hasUsableSettings = $true
            }
            if ($sourceRow -is [string]) {
                $originalPswsRows.Add($row, $sourceRow)
            }
            $endpointSettings.Add($row)
        }
    }

    return [pscustomobject]@{
        Rows     = $endpointSettings.ToArray()
        IsUsable = $hasUsableSettings
        OriginalPswsRows = $originalPswsRows
    }
}

function ConvertTo-PurviewDlpFileQuarantineSetting {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Record
    )

    $rawSetting = if ($record.PSObject.Properties.Name -contains 'SpoQuarantineFileSettings') {
        ConvertFrom-PurviewJsonValue -Value $record.SpoQuarantineFileSettings
    }
    else {
        $null
    }

    $location = if ($null -ne $rawSetting -and $rawSetting.PSObject.Properties.Name -contains 'SpoQuarantineLocation') {
        [string]$rawSetting.SpoQuarantineLocation
    }
    else {
        $null
    }

    $message = if ($null -ne $rawSetting -and $rawSetting.PSObject.Properties.Name -contains 'SpoQuarantineText') {
        [string]$rawSetting.SpoQuarantineText
    }
    else {
        $null
    }

    $enabled = -not [string]::IsNullOrWhiteSpace($location)

    return [pscustomobject][ordered]@{
        Enabled     = $enabled
        Location    = $location
        Message     = $message
        Description = if ($enabled) {
            'SharePoint-based DLP file quarantine is configured.'
        }
        else {
            'SharePoint-based DLP file quarantine is not configured.'
        }
        Raw         = $rawSetting
    }
}

function ConvertTo-PurviewEndpointDlpAdvancedClassificationSetting {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$EndpointSettings
    )

    return [pscustomobject][ordered]@{
        Enabled                 = $endpointSettings.AdvancedClassificationEnabled
        BandwidthLimitEnabled   = $endpointSettings.BandwidthLimitEnabled
        DailyBandwidthLimitInMb = $endpointSettings.DailyBandwidthLimitInMb
        Description             = if ($endpointSettings.AdvancedClassificationEnabled) {
            'Advanced classification scanning and protection is enabled for endpoint DLP.'
        }
        else {
            'Advanced classification scanning and protection is disabled for endpoint DLP.'
        }
        RawSettings             = [pscustomobject][ordered]@{
            AdvancedClassificationEnabled = @($endpointSettings.SettingsByName['AdvancedClassificationEnabled'])[0]
            BandwidthLimitEnabled         = @($endpointSettings.SettingsByName['BandwidthLimitEnabled'])[0]
            DailyBandwidthLimitInMb       = @($endpointSettings.SettingsByName['DailyBandwidthLimitInMB'])[0]
        }
    }
}

function ConvertTo-PurviewEndpointDlpAlwaysOnDiagnosticsSetting {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$EndpointSettings
    )

    return [pscustomobject][ordered]@{
        Enabled                    = $endpointSettings.TraceEventMonitoringEnabled
        RetentionDays              = $endpointSettings.TraceFileRetentionInDays
        MaximumStoragePerDeviceInMb = $endpointSettings.TraceFolderSizeLimitInMb
        Description                = if ($endpointSettings.TraceEventMonitoringEnabled) {
            'Always-on diagnostics is enabled for protected Windows devices.'
        }
        else {
            'Always-on diagnostics is disabled for protected Windows devices.'
        }
        RawSettings                = @(
            @($endpointSettings.SettingsByName['TraceEventMonitoringEnabled'])[0]
            @($endpointSettings.SettingsByName['TraceFileRetentionInDays'])[0]
            @($endpointSettings.SettingsByName['TraceFolderSizeLimitInMB'])[0]
        ) | Where-Object { $null -ne $_ }
    }
}

function ConvertTo-PurviewEndpointDlpApplicationGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [string]$ApplicationName,

        [string]$ExecutableName,

        [switch]$QuarantinedOnly,

        [switch]$FfeEnabledOnly,

        [Parameter(Mandatory)]
        [pscustomobject]$State
    )

    $hasApplicationFilter = (-not [string]::IsNullOrWhiteSpace($ApplicationName)) -or (-not [string]::IsNullOrWhiteSpace($ExecutableName)) -or $QuarantinedOnly -or $FfeEnabledOnly

    $output = foreach ($group in @($state.ApplicationGroups)) {
        $applications = foreach ($application in @($group.Apps)) {
            [pscustomobject][ordered]@{
                Name                        = if ($application.PSObject.Properties.Name -contains 'Name') { [string]$application.Name } else { $null }
                ExecutableName              = if ($application.PSObject.Properties.Name -contains 'ExecutableName') { [string]$application.ExecutableName } else { $null }
                FastFileEnumerationEnabled  = ConvertFrom-PurviewBooleanValue $application.FfeEnabled
                Quarantine                  = ConvertFrom-PurviewBooleanValue $application.Quarantine
                Raw                         = $application
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($ApplicationName)) {
            $applications = @($applications | Where-Object { $_.Name -like $ApplicationName })
        }

        if (-not [string]::IsNullOrWhiteSpace($ExecutableName)) {
            $applications = @($applications | Where-Object { $_.ExecutableName -like $ExecutableName })
        }

        if ($QuarantinedOnly) {
            $applications = @($applications | Where-Object { $_.Quarantine -eq $true })
        }

        if ($FfeEnabledOnly) {
            $applications = @($applications | Where-Object { $_.FastFileEnumerationEnabled -eq $true })
        }

        if ($hasApplicationFilter -and @($applications).Count -eq 0) {
            continue
        }

        [pscustomobject][ordered]@{
            Name             = if ($group.PSObject.Properties.Name -contains 'Name') { [string]$group.Name } else { $null }
            Id               = if ($group.PSObject.Properties.Name -contains 'Id') { [string]$group.Id } else { $null }
            Description      = if ($group.PSObject.Properties.Name -contains 'Description') { [string]$group.Description } else { $null }
            ApplicationCount = @($applications).Count
            Applications     = @($applications)
            Raw              = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}

function Get-PurviewEndpointDlpEntryPropertyBag {
    param([object]$ResolvedObject)

    $propertyBag = @{}
    if ($resolvedObject -is [System.Collections.IDictionary]) {
        foreach ($key in @($resolvedObject.Keys)) {
            $propertyBag[[string]$key] = $resolvedObject[$key]
        }
    }
    else {
        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            $propertyBag[$property.Name] = $property.Value
        }
    }

    return $propertyBag
}

function ConvertTo-PurviewEndpointDlpApplicationRecord {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedObject = if ($InputObject -is [string]) {
            ConvertFrom-PurviewJsonValue -Value $InputObject
        }
        else {
            $InputObject
        }

        if ($null -eq $resolvedObject) {
            throw 'An endpoint DLP application entry cannot be null.'
        }

        $propertyBag = Get-PurviewEndpointDlpEntryPropertyBag -ResolvedObject $resolvedObject

        $getPropertyValue = {
            param(
                [string[]]$Candidates
            )

            foreach ($candidateName in $Candidates) {
                if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                    return $propertyBag[$candidateName]
                }
            }

            return $null
        }

        $name = & $getPropertyValue @('Name', 'name')
        if ([string]::IsNullOrWhiteSpace([string]$name)) {
            throw 'Each endpoint DLP application entry must include Name.'
        }

        $executableName = & $getPropertyValue @('ExecutableName', 'Executable', 'executableName', 'executable')
        if ([string]::IsNullOrWhiteSpace([string]$executableName)) {
            throw 'Each endpoint DLP application entry must include ExecutableName.'
        }

        $toBoolean = {
            param(
                [object]$Value,
                [bool]$DefaultValue
            )

            if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
                return $DefaultValue
            }

            if ($Value -is [bool]) {
                return $Value
            }

            if ([string]$Value -match '^(true|false)$') {
                return [bool]::Parse([string]$Value)
            }

            return $DefaultValue
        }

        $output = [ordered]@{
            ExecutableName = [string]$executableName
            Name           = [string]$name
            Quarantine     = & $toBoolean (& $getPropertyValue @('Quarantine', 'quarantine', 'AutoQuarantineEnabled', 'AutoQuarantine')) $false
            FfeEnabled     = & $toBoolean (& $getPropertyValue @('FfeEnabled', 'ffeEnabled', 'FastFileEnumerationEnabled', 'FileEvidenceEnabled', 'CollectAsEvidence')) $false
        }

        foreach ($propertyName in @($propertyBag.Keys)) {
            if ($output.Contains($propertyName)) {
                continue
            }

            if ($propertyName -cmatch '^(ExecutableName|Name|Quarantine|FfeEnabled)$') {
                $output[$propertyName] = $propertyBag[$propertyName]
            }
        }

        return $output
    }
}

function ConvertTo-PurviewEndpointDlpDefaultPathExclusionSetting {
    param(
        [object]$EndpointSettings,
        [object]$PlatformMetadata
    )

    $enabled = $null
    if ($endpointSettings.PSObject.Properties.Name -contains $platformMetadata.DefaultSettingName) {
        $enabled = $endpointSettings.($platformMetadata.DefaultSettingName)
    }

    return [pscustomobject][ordered]@{
        Platform   = $platformMetadata.Platform
        Enabled    = $enabled
        Description = if ($enabled) {
            "Recommended path exclusions are included for $($platformMetadata.Platform) endpoint DLP."
        }
        else {
            "Recommended path exclusions are not included for $($platformMetadata.Platform) endpoint DLP."
        }
        RawSetting = @($endpointSettings.SettingsByName[$platformMetadata.DefaultSettingName])[0]
    }
}

function ConvertTo-PurviewEndpointDlpFileExtensionGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [Parameter(Mandatory)]
        [pscustomobject]$State
    )

    $output = foreach ($group in @($state.FileExtensionGroups)) {
        $extensions = @($group.extensions | ForEach-Object { ConvertTo-PurviewFileExtensionValue -InputObject $_ })

        [pscustomobject][ordered]@{
            Name           = [string]$group.groupName
            Id             = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            ExtensionCount = $extensions.Count
            Extensions     = $extensions
            Raw            = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}

function ConvertTo-PurviewEndpointDlpGroupJson {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object[]]$Groups
    )

    $sanitizedGroups = @(
        foreach ($group in @($Groups)) {
            if ($null -eq $group) {
                continue
            }

            $sanitizedGroup = [ordered]@{}
            foreach ($property in @($group.PSObject.Properties)) {
                if ($property.Name -ceq 'groupId') {
                    continue
                }

                $sanitizedGroup[$property.Name] = $property.Value
            }

            [pscustomobject]$sanitizedGroup
        }
    )

    return (@{
        groups = $sanitizedGroups
    } | ConvertTo-Json -Depth 25 -Compress)
}

function ConvertTo-PurviewEndpointDlpPathExclusion {
    param(
        [object]$Setting,
        [object]$PlatformMetadata
    )

    $defaultExclusionsEnabled = $null
    if ($setting.PSObject.Properties.Name -contains $platformMetadata.DefaultSettingName) {
        $defaultExclusionsEnabled = $setting.($platformMetadata.DefaultSettingName)
    }

    $rawSettings = @()
    if (
        $setting.PSObject.Properties.Name -contains 'SettingsByName' -and
        $null -ne $setting.SettingsByName -and
        $setting.SettingsByName.Contains($platformMetadata.SettingName)
    ) {
        $rawSettings = @($setting.SettingsByName[$platformMetadata.SettingName])
    }

    $output = foreach ($entry in $rawSettings) {
        $resolvedPath = $null
        if ($entry.PSObject.Properties.Name -contains 'Value' -and -not [string]::IsNullOrWhiteSpace([string]$entry.Value)) {
            $resolvedPath = [string]$entry.Value
        }

        if ([string]::IsNullOrWhiteSpace($resolvedPath)) {
            continue
        }

        [pscustomobject][ordered]@{
            Platform                 = $platformMetadata.Platform
            Path                     = $resolvedPath
            DefaultExclusionsEnabled = $defaultExclusionsEnabled
            Raw                      = if ($entry.PSObject.Properties.Name -contains 'Raw') { $entry.Raw } else { $entry }
        }
    }

    return @($output)
}

function ConvertTo-PurviewEndpointDlpPrinterGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [Parameter(Mandatory)]
        [pscustomobject]$State
    )

    $output = foreach ($group in @($state.PrinterGroups)) {
        $printers = foreach ($printer in @($group.printers)) {
            [pscustomobject][ordered]@{
                Alias                           = [string]$printer.alias
                FriendlyPrinterName             = if ($printer.PSObject.Properties.Name -contains 'name') { [string]$printer.name } else { $null }
                UsbPrinter                      = ConvertFrom-PurviewBooleanValue $printer.usbPrinter
                UsbProductId                    = if ($printer.PSObject.Properties.Name -contains 'usbProductId') { [string]$printer.usbProductId } else { $null }
                UsbVendorId                     = if ($printer.PSObject.Properties.Name -contains 'usbVendorId') { [string]$printer.usbVendorId } else { $null }
                From                            = if ($printer.PSObject.Properties.Name -contains 'from') { [string]$printer.from } else { $null }
                To                              = if ($printer.PSObject.Properties.Name -contains 'to') { [string]$printer.to } else { $null }
                PrintToFile                     = ConvertFrom-PurviewBooleanValue $printer.printToFile
                UniversalPrintDeployedOnPrinter = ConvertFrom-PurviewBooleanValue $printer.universalPrintDeployedOnPrinter
                CorporatePrinter                = ConvertFrom-PurviewBooleanValue $printer.corporatePrinter
                NonUsbLocalPrinter              = ConvertFrom-PurviewBooleanValue $printer.nonUsbLocalPrinter
                Raw                             = $printer
            }
        }

        [pscustomobject][ordered]@{
            Name         = [string]$group.groupName
            Id           = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            PrinterCount = @($printers).Count
            Printers     = @($printers)
            Raw          = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}

function Resolve-PurviewCloudServiceDomain {
    param([object]$Value)

    # Avoid member enumeration turning a singleton list into a removal target.
    if ($Value -is [System.Collections.IList]) { return }
    if ($Value -is [string]) {
        if ($Value.TrimStart().StartsWith('[')) { return }
        $Value = ConvertFrom-PurviewJsonValue -Value $Value
        if ($Value -is [string]) { return $Value }
    }
    foreach ($name in 'Domain', 'Name', 'Value', 'Host', 'Url', 'Site') {
        $candidate = $Value.$name
        if ($null -eq $candidate) { continue }
        if ($candidate -isnot [string]) { return }
        if (-not [string]::IsNullOrWhiteSpace($candidate)) { return $candidate }
    }
}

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
        # Validate known scalars before JSON parsing or pipeline enumeration can unwrap arrays.
        if ($settingName -in 'AdvancedClassificationEnabled', 'BandwidthLimitEnabled', 'AuditFileActivity',
            'serverDlpEnabled', 'DefaultPathExclusionsEnabled', 'MacDefaultPathExclusionsEnabled',
            'NetworkPathEnforcementEnabled', 'TraceEventMonitoringEnabled') {
            $normalizedValue = ConvertFrom-PurviewBooleanValue $normalizedValue
        }
        elseif ($settingName -in 'DailyBandwidthLimitInMB', 'TraceFolderSizeLimitInMB', 'TraceFileRetentionInDays',
            'CustomBusinessJustificationNotification') {
            $normalizedValue = ConvertFrom-PurviewIntegerValue $normalizedValue
        }
        elseif ($normalizedValue -is [string] -and $settingName -notin 'PathExclusion', 'MacPathExclusion', 'UnallowedApp', 'UnallowedBrowser') {
            if ($normalizedValue -match '\A(true|false)\p{Cc}*\z') {
                $normalizedValue = ConvertFrom-PurviewBooleanValue $normalizedValue
            }
            elseif ($normalizedValue -match '\A-?\d+\p{Cc}*\z') {
                $normalizedValue = ConvertFrom-PurviewIntegerValue $normalizedValue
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
        EvidenceCollectionEnabled        = ConvertFrom-PurviewBooleanValue -Value (& $getSingleSettingValue 'EvidenceStoreSettings').FileEvidenceIsEnabled
        EvidenceRetentionInDays          = ConvertFrom-PurviewIntegerValue -Value (& $getSingleSettingValue 'EvidenceStoreSettings').NumberOfDaysToRetain
        EvidenceStoreType                = if ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) { [string](& $getSingleSettingValue 'EvidenceStoreSettings').Store } else { $null }
        EvidenceStorageAccounts          = if (($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings')) -and ($null -ne (& $getSingleSettingValue 'EvidenceStoreSettings').StorageAccounts)) { @((& $getSingleSettingValue 'EvidenceStoreSettings').StorageAccounts) } else { @() }
        Settings                         = @($allSettings)
        SettingsByName                   = $settingsByName
        Raw                              = $state.Record
    }
}

function ConvertTo-PurviewFileExtensionValue {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedValue = $null
        if ($InputObject -is [string]) {
            $resolvedValue = $InputObject
        }
        else {
            foreach ($candidateName in @('Extension', 'FileExtension', 'extension', 'fileExtension', 'Value', 'value')) {
                if ($InputObject.PSObject.Properties.Name -contains $candidateName -and -not [string]::IsNullOrWhiteSpace([string]$InputObject.$candidateName)) {
                    $resolvedValue = [string]$InputObject.$candidateName
                    break
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace([string]$resolvedValue)) {
            throw 'A file extension value cannot be null or empty.'
        }

        $normalizedValue = [string]$resolvedValue
        while ($normalizedValue.StartsWith('.')) {
            $normalizedValue = $normalizedValue.Substring(1)
        }

        if ([string]::IsNullOrWhiteSpace($normalizedValue)) {
            throw 'A file extension value must contain at least one non-period character.'
        }

        return $normalizedValue
    }
}

function ConvertTo-PurviewPolicyConfigApplicationGroupPswsString {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object]$InputObject
    )

    $resolvedObject = if ($InputObject -is [string]) {
        ConvertFrom-PurviewJsonValue -Value $InputObject
    }
    else {
        $InputObject
    }

    if ($null -eq $resolvedObject) {
        throw 'An endpoint DLP application group entry cannot be null.'
    }

    $groupOutput = [ordered]@{}
    foreach ($property in @($resolvedObject.PSObject.Properties)) {
        if ($property.Name -eq 'Apps') {
            $normalizedApps = @($property.Value | ForEach-Object { ConvertTo-PurviewEndpointDlpApplicationRecord -InputObject $_ } | ForEach-Object { [pscustomobject]$_ })
            $groupOutput[$property.Name] = ConvertTo-Json -InputObject $normalizedApps -Depth 25 -Compress
            continue
        }

        $groupOutput[$property.Name] = $property.Value
    }

    if (-not $groupOutput.Contains('Apps')) {
        $groupOutput['Apps'] = '[]'
    }

    return ($groupOutput | ConvertTo-Json -Depth 25 -Compress)
}

function ConvertTo-PurviewPolicyConfigPswsString {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object]$InputObject
    )

    if ($null -eq $InputObject) {
        return '{}'
    }

    return ConvertTo-Json -InputObject $InputObject -Depth 100 -Compress
}

function ConvertTo-PurviewPrinterRecord {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedObject = if ($InputObject -is [string]) {
            ConvertFrom-PurviewJsonValue -Value $InputObject
        }
        else {
            $InputObject
        }

        if ($null -eq $resolvedObject) {
            throw 'A printer entry cannot be null.'
        }

        $propertyBag = Get-PurviewEndpointDlpEntryPropertyBag -ResolvedObject $resolvedObject

        $alias = $null
        foreach ($candidateName in @('Alias', 'alias')) {
            if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                $alias = [string]$propertyBag[$candidateName]
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($alias)) {
            throw 'Each printer entry must include Alias.'
        }

        $output = [ordered]@{
            alias = $alias
        }

        $mappedProperties = @(
            @{ OutputName = 'name'; Candidates = @('FriendlyPrinterName', 'Name', 'name'); ValueType = 'string' },
            @{ OutputName = 'usbPrinter'; Candidates = @('UsbPrinter', 'usbPrinter'); ValueType = 'boolString' },
            @{ OutputName = 'usbProductId'; Candidates = @('UsbProductId', 'usbProductId'); ValueType = 'string' },
            @{ OutputName = 'usbVendorId'; Candidates = @('UsbVendorId', 'usbVendorId'); ValueType = 'string' },
            @{ OutputName = 'from'; Candidates = @('From', 'from'); ValueType = 'string' },
            @{ OutputName = 'to'; Candidates = @('To', 'to'); ValueType = 'string' },
            @{ OutputName = 'printToFile'; Candidates = @('PrintToFile', 'printToFile'); ValueType = 'boolString' },
            @{ OutputName = 'universalPrintDeployedOnPrinter'; Candidates = @('UniversalPrintDeployedOnPrinter', 'universalPrintDeployedOnPrinter'); ValueType = 'boolString' },
            @{ OutputName = 'corporatePrinter'; Candidates = @('CorporatePrinter', 'corporatePrinter'); ValueType = 'boolString' },
            @{ OutputName = 'nonUsbLocalPrinter'; Candidates = @('NonUsbLocalPrinter', 'nonUsbLocalPrinter'); ValueType = 'boolString' }
        )

        foreach ($mapping in $mappedProperties) {
            foreach ($candidateName in $mapping.Candidates) {
                if (-not $propertyBag.ContainsKey($candidateName)) {
                    continue
                }

                $candidateValue = $propertyBag[$candidateName]
                if ($null -eq $candidateValue) {
                    continue
                }

                if ($mapping.ValueType -eq 'boolString') {
                    if ($candidateValue -is [bool]) {
                        $output[$mapping.OutputName] = ([string]$candidateValue).ToLowerInvariant()
                        break
                    }

                    if (-not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                        $output[$mapping.OutputName] = ([string]$candidateValue).ToLowerInvariant()
                        break
                    }
                }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$candidateValue)) {
                    $output[$mapping.OutputName] = [string]$candidateValue
                    break
                }
            }
        }

        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            if ($output.Contains($property.Name)) {
                continue
            }

            if ($property.Name -cmatch '^(alias|name|usbPrinter|usbProductId|usbVendorId|from|to|printToFile|universalPrintDeployedOnPrinter|corporatePrinter|nonUsbLocalPrinter)$') {
                if ($property.Value -is [bool]) {
                    $output[$property.Name] = ([string]$property.Value).ToLowerInvariant()
                }
                else {
                    $output[$property.Name] = $property.Value
                }
            }
        }

        if (-not $output.Contains('usbPrinter')) {
            if ($output.Contains('usbProductId') -or $output.Contains('usbVendorId')) {
                $output['usbPrinter'] = 'true'
            }
            else {
                $output['usbPrinter'] = 'false'
            }
        }

        $identifierKeys = @($output.Keys | Where-Object { $_ -notin @('alias', 'usbPrinter') })
        if ($identifierKeys.Count -eq 0) {
            throw "Printer entry '$alias' must include at least one identifier such as FriendlyPrinterName, UsbProductId, UsbVendorId, or a supported printer flag."
        }

        return $output
    }
}

function ConvertTo-PurviewRemovableMediaGroup {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$Name,

        [string]$Id,

        [Parameter(Mandatory)]
        [pscustomobject]$State
    )

    $output = foreach ($group in @($state.RemovableMediaGroups)) {
        $devices = foreach ($device in @($group.removableMedia)) {
            [pscustomobject][ordered]@{
                Alias              = [string]$device.alias
                SerialNumberId     = if ($device.PSObject.Properties.Name -contains 'serialNumberId') { [string]$device.serialNumberId } else { $null }
                ProductId          = if ($device.PSObject.Properties.Name -contains 'removableMediaPID') { [string]$device.removableMediaPID } else { $null }
                VendorId           = if ($device.PSObject.Properties.Name -contains 'removableMediaVID') { [string]$device.removableMediaVID } else { $null }
                DeviceId           = if ($device.PSObject.Properties.Name -contains 'deviceId') { [string]$device.deviceId } else { $null }
                DeviceInstancePath = if ($device.PSObject.Properties.Name -contains 'deviceInstancePath') { [string]$device.deviceInstancePath } else { $null }
                HardwareId         = if ($device.PSObject.Properties.Name -contains 'hardwareId') { [string]$device.hardwareId } else { $null }
                FriendlyName       = if ($device.PSObject.Properties.Name -contains 'friendlyName') { [string]$device.friendlyName } else { $null }
                Raw                = $device
            }
        }

        [pscustomobject][ordered]@{
            Name          = [string]$group.groupName
            Id            = if ($group.PSObject.Properties.Name -contains 'groupId') { [string]$group.groupId } else { $null }
            DeviceCount   = @($devices).Count
            RemovableMedia = @($devices)
            Raw           = $group
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $output = @($output | Where-Object { $_.Name -like $Name })
    }

    if (-not [string]::IsNullOrWhiteSpace($Id)) {
        $output = @($output | Where-Object { $_.Id -eq $Id })
    }

    return @($output)
}

function ConvertTo-PurviewRemovableMediaRecord {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object]$InputObject
    )

    process {
        $resolvedObject = if ($InputObject -is [string]) {
            ConvertFrom-PurviewJsonValue -Value $InputObject
        }
        else {
            $InputObject
        }

        if ($null -eq $resolvedObject) {
            throw 'A removable media entry cannot be null.'
        }

        $propertyBag = Get-PurviewEndpointDlpEntryPropertyBag -ResolvedObject $resolvedObject

        $alias = $null
        foreach ($candidateName in @('Alias', 'alias')) {
            if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                $alias = [string]$propertyBag[$candidateName]
                break
            }
        }

        if ([string]::IsNullOrWhiteSpace($alias)) {
            throw 'Each removable media entry must include Alias.'
        }

        $output = [ordered]@{
            alias = $alias
        }

        $mappedProperties = @(
            @{ OutputName = 'serialNumberId'; Candidates = @('SerialNumberId', 'serialNumberId') },
            @{ OutputName = 'removableMediaPID'; Candidates = @('ProductId', 'UsbProductId', 'USBProductId', 'removableMediaPID') },
            @{ OutputName = 'removableMediaVID'; Candidates = @('VendorId', 'UsbVendorId', 'USBVendorId', 'removableMediaVID') },
            @{ OutputName = 'deviceId'; Candidates = @('DeviceId', 'deviceId') },
            @{ OutputName = 'deviceInstancePath'; Candidates = @('DeviceInstancePath', 'deviceInstancePath') },
            @{ OutputName = 'hardwareId'; Candidates = @('HardwareId', 'hardwareId') },
            @{ OutputName = 'friendlyName'; Candidates = @('FriendlyName', 'FriendlyUsbDeviceName', 'friendlyName') }
        )

        foreach ($mapping in $mappedProperties) {
            foreach ($candidateName in $mapping.Candidates) {
                if ($propertyBag.ContainsKey($candidateName) -and -not [string]::IsNullOrWhiteSpace([string]$propertyBag[$candidateName])) {
                    $output[$mapping.OutputName] = [string]$propertyBag[$candidateName]
                    break
                }
            }
        }

        foreach ($property in @($resolvedObject.PSObject.Properties)) {
            if ($output.Contains($property.Name)) {
                continue
            }

            if ($property.Name -cmatch '^(alias|serialNumberId|removableMediaPID|removableMediaVID|deviceId|deviceInstancePath|hardwareId|friendlyName)$') {
                $output[$property.Name] = $property.Value
            }
        }

        if ($output.Keys.Count -le 1) {
            throw "Removable media entry '$alias' must include at least one identifier such as SerialNumberId or ProductId."
        }

        return $output
    }
}

function Get-PurviewEndpointDlpScalarReadbackExpectation {
    param(
        [object[]]$Rows,
        [System.Collections.IDictionary]$Changes,
        [hashtable]$SiblingTypes
    )

    $expected = @{}
    foreach ($name in $Changes.Keys) {
        $expected[$name] = $Changes[$name]
    }

    foreach ($name in $SiblingTypes.Keys) {
        if ($expected.ContainsKey($name)) {
            continue
        }

        $siblings = @($Rows | Where-Object Setting -eq $name)
        if ($siblings.Count -eq 0) {
            $expected[$name] = $null
            continue
        }

        $value = $siblings[0].Value
        $parsed = if ($SiblingTypes[$name] -eq [bool]) {
            ConvertFrom-PurviewBooleanValue $value
        }
        else {
            ConvertFrom-PurviewIntegerValue $value
        }

        if ($siblings.Count -ne 1 -or $null -eq $parsed) {
            throw 'Purview PolicyConfig did not include a valid scalar value for a setting that must be preserved.'
        }
        $expected[$name] = $parsed
    }

    return $expected
}

function Get-PurviewEndpointDlpUnallowedEntryMutation {
    param(
        [object[]]$Rows,
        [string]$SettingName,
        [object[]]$Requested
    )

    $requestedByName = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $Requested) {
        if ($requestedByName.Contains($entry.Value)) {
            throw 'Each -Name value must be unique within a request. Names are compared case-insensitively.'
        }
        $requestedByName.Add($entry.Value, $entry)
    }

    $targets = @{}
    foreach ($name in $requestedByName.Keys) {
        $matching = @($Rows | Where-Object { $_.Setting -eq $SettingName -and $_.Value -eq $name })
        if ($matching.Count) {
            $exact = $matching | Where-Object Value -CEQ $name | Select-Object -First 1
            $targets[$name] = ($exact ?? $matching[0]).Value
        }
    }

    $changed = $false
    $updatedRows = @(
        foreach ($row in $Rows) {
            if ($row.Setting -ne $SettingName -or -not $targets.ContainsKey($row.Value) -or
                $row.Value -cne $targets[$row.Value] -or $row.Executable -eq $requestedByName[$row.Value].Executable) {
                $row
                continue
            }

            $updated = [ordered]@{}
            foreach ($property in $row.PSObject.Properties) {
                $updated[$property.Name] = $property.Value
            }
            $updated.Executable = $requestedByName[$row.Value].Executable
            [pscustomobject]$updated
            $changed = $true
        }

        foreach ($name in $requestedByName.Keys) {
            if (-not $targets.ContainsKey($name)) {
                $requestedByName[$name]
                $changed = $true
            }
        }
    )

    return [pscustomobject]@{ Rows = $updatedRows; Changed = $changed }
}

function Get-PurviewPolicyConfigMutationParameter {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$State,

        [AllowNull()]
        [object[]]$ApplicationGroups,

        [AllowNull()]
        [object[]]$PrinterGroups,

        [AllowNull()]
        [object[]]$RemovableMediaGroups,

        [AllowNull()]
        [object[]]$NetworkShareGroups,

        [AllowNull()]
        [object[]]$FileExtensionGroups,

        [AllowNull()]
        [object[]]$EndpointDlpSettings,

        [switch]$ClearPlaceholderOnlyEndpointDlpSettings
    )

        # Set-PolicyConfig carries the endpoint list even for group and quarantine edits.
        if (-not $State.HasWritableEndpointDlpSettings) {
            throw 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
        }

        $resolvedApplicationGroups = if ($PSBoundParameters.ContainsKey('ApplicationGroups')) { @($ApplicationGroups) } else { @($State.ApplicationGroups) }
        $resolvedPrinterGroups = if ($PSBoundParameters.ContainsKey('PrinterGroups')) { @($PrinterGroups) } else { @($State.PrinterGroups) }
        $resolvedRemovableMediaGroups = if ($PSBoundParameters.ContainsKey('RemovableMediaGroups')) { @($RemovableMediaGroups) } else { @($State.RemovableMediaGroups) }
        $resolvedNetworkShareGroups = if ($PSBoundParameters.ContainsKey('NetworkShareGroups')) { @($NetworkShareGroups) } else { @($State.NetworkShareGroups) }
        $resolvedFileExtensionGroups = if ($PSBoundParameters.ContainsKey('FileExtensionGroups')) { @($FileExtensionGroups) } else { @($State.FileExtensionGroups) }
        $resolvedEndpointDlpSettings = if ($PSBoundParameters.ContainsKey('EndpointDlpSettings')) { @($EndpointDlpSettings) } else { @($State.EndpointDlpSettings) }

        # A placeholder-only list cannot confirm removal of the last named setting.
        if ($ClearPlaceholderOnlyEndpointDlpSettings -and -not ($resolvedEndpointDlpSettings | Where-Object Setting)) {
            $resolvedEndpointDlpSettings = @()
        }

        $wireRows = @(foreach ($row in $resolvedEndpointDlpSettings) {
            if ($null -ne $row -and $State.OriginalEndpointDlpPswsRows -and $State.OriginalEndpointDlpPswsRows.ContainsKey($row)) {
                $State.OriginalEndpointDlpPswsRows[$row]
            }
            else {
                ConvertTo-PurviewPolicyConfigPswsString -InputObject $row
            }
        })

        $parameters = @{
            DlpAppGroupsPsws            = @($resolvedApplicationGroups | ForEach-Object { ConvertTo-PurviewPolicyConfigApplicationGroupPswsString -InputObject $_ })
            DlpPrinterGroups            = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedPrinterGroups
            DlpRemovableMediaGroups     = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedRemovableMediaGroups
            DlpNetworkShareGroups       = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedNetworkShareGroups
            EndpointDlpGlobalSettingsPsws = $wireRows
            SiteGroupsPsws              = @($State.Record.SiteGroupsPsws ?? @())
            DlpExtensionGroups          = ConvertTo-PurviewEndpointDlpGroupJson -Groups $resolvedFileExtensionGroups
        }

        $whenChangedUtc = $State.Record.PSObject.Properties['WhenChangedUTC']
        if ($whenChangedUtc.Value -is [string] -and -not [string]::IsNullOrWhiteSpace($whenChangedUtc.Value)) {
            $parameters.ConcurrencyToken = $whenChangedUtc.Value
        }

        return $parameters
    }

function Invoke-PurviewPolicyConfigWrite {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Parameters,

        [string]$TenantId,

        [ValidateSet('EndpointDlpSettings', 'DeviceDiagnosticsSettings', 'FileQuarantine', 'UserbasedAggregation')]
        [string]$SettingId = 'EndpointDlpSettings'
    )

    $request = @{
        CmdletName        = 'Set-PolicyConfig'
        RefererPath       = "/settings/application-settings/datalossprevention?settingid=$SettingId"
        ClientPage        = 'settings_appview@scc-runtime'
        TenantId          = $TenantId
        Parameters        = $Parameters
        AdditionalHeaders = @{ Origin = 'https://purview.microsoft.com'; 'x-servicetype' = 'Ucc' }
        RejectionErrorId  = 'PurviewPolicyConfigWriteRejected'
    }
    Invoke-PurviewAdminApiCommand @request
}

function Get-PurviewPolicyConfigState {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [hashtable]$Headers,

        [switch]$AllowSingletonEndpointDlpSettings,

        [switch]$RequireHttp200
    )

    $assertSuccessfulRead = {
        param($Payload)

        if ($Payload.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -and
            ($null -ne $Payload.PSObject.Properties['error'].Value -or
                $Payload.PSObject.Properties['ResultStatus'].Value -in 'Failed', 'Failure', 'Error' -or
                (Get-PurviewAdminApiErrorMessage -Response $Payload))) {
            throw 'Purview PolicyConfig reported an unsuccessful settings read.'
        }
    }

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSetting' -TenantId $TenantId -Headers $Headers -PreserveJsonArray -RequireHttp200:$RequireHttp200 -PreserveJsonDateStrings
    # Successful PolicyConfig envelopes can include an ErrorData template.
    # Only ignore the template when every field is an empty string. Leave the
    # original response, sibling errors and selected record checks intact.
    $envelope = $response
    $errorData = $response.ErrorData
    if ($response.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -and
        $response.ResultData -is [array] -and $response.ResultData.Count -gt 0 -and
        [string]::IsNullOrWhiteSpace([string]$response.Message) -and
        $errorData.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject] -and
        $errorData.PSObject.Properties['ErrorType'] -and $errorData.PSObject.Properties['ErrorMessage'] -and
        -not ($errorData.PSObject.Properties | Where-Object { $_.Value -isnot [string] -or $_.Value.Length -ne 0 })) {
        $envelope = $response.PSObject.Copy()
        $envelope.PSObject.Properties.Remove('ErrorData')
    }
    & $assertSuccessfulRead $envelope

    $record = $null
    $responseProperties = $response.PSObject.Properties.Name
    $hasResultData = $responseProperties -contains 'ResultData'
    $hasValue = $responseProperties -contains 'value'

    if ($hasResultData -and @($response.ResultData).Count -gt 0) {
        $record = @($response.ResultData)[0]
    }
    elseif ($hasValue -and @($response.value).Count -gt 0) {
        $record = @($response.value)[0]
    }
    elseif (-not ($hasResultData -or $hasValue)) {
        if ($response -is [System.Collections.IEnumerable] -and $response -isnot [string]) {
            $record = @($response)[0]
        }
        else {
            $record = $response
        }
    }

    if ($null -eq $record) {
        throw 'Purview PolicyConfig did not include a settings record.'
    }

    if ($record.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        throw 'Purview PolicyConfig returned a malformed settings record.'
    }

    if (-not [object]::ReferenceEquals($response, $record)) {
        & $assertSuccessfulRead $record
    }

    # Field presence identifies a settings record, including partial records and empty lists.
    $settingsProperties = @(
        'EndpointDlpGlobalSettingsPsws', 'EndpointDlpGlobalSettings'
        'DlpAppGroupsPsws', 'DlpAppGroups'
        'DlpPrinterGroupsPsws', 'DlpPrinterGroups'
        'DlpRemovableMediaGroupsPsws', 'DlpRemovableMediaGroups'
        'DlpNetworkShareGroupsPsws', 'DlpNetworkShareGroups'
        'DlpExtensionGroupsPsws', 'DlpExtensionGroups'
        'SiteGroupsPsws'
        'IsUserBaseDlpAlertAggregationEnabled', 'AggregationTimeWindowForDlpAlerts'
        'SpoQuarantineFileSettings'
    )
    if (-not ($record.PSObject.Properties.Name | Where-Object { $_ -in $settingsProperties } | Select-Object -First 1)) {
        throw 'Purview PolicyConfig returned an unrecognized settings record.'
    }

    $convertGroupRecord = {
        param(
            [Parameter(Mandatory)]
            [pscustomobject]$GroupRecord,

            [string]$CollectionProperty
        )

        $groupHash = [ordered]@{}
        foreach ($property in @($GroupRecord.PSObject.Properties)) {
            if (-not [string]::IsNullOrWhiteSpace($CollectionProperty) -and $property.Name -eq $CollectionProperty) {
                $groupHash[$property.Name] = @($property.Value)
                continue
            }

            $groupHash[$property.Name] = $property.Value
        }

        return [pscustomobject]$groupHash
    }

    $getGroupCollection = {
        param(
            [Parameter(Mandatory)]
            [string]$PswsProperty,

            [Parameter(Mandatory)]
            [string]$GroupedProperty,

            [string]$CollectionProperty
        )

        $groups = [System.Collections.Generic.List[object]]::new()
        $pswsGroups = $record.PSObject.Properties[$PswsProperty]
        if ($null -ne $pswsGroups -and $null -ne $pswsGroups.Value -and @($pswsGroups.Value).Count -gt 0) {
            foreach ($item in @($pswsGroups.Value)) {
                $parsedItem = ConvertFrom-PurviewJsonValue -Value $item
                if ($null -ne $parsedItem) {
                    $groups.Add((& $convertGroupRecord -GroupRecord $parsedItem -CollectionProperty $CollectionProperty))
                }
            }
        }
        elseif ($record.PSObject.Properties.Name -contains $GroupedProperty -and -not [string]::IsNullOrWhiteSpace([string]$record.$GroupedProperty)) {
            $parsedGroups = ConvertFrom-PurviewJsonValue -Value $record.$GroupedProperty
            foreach ($group in @($parsedGroups.groups)) {
                $groups.Add((& $convertGroupRecord -GroupRecord $group -CollectionProperty $CollectionProperty))
            }
        }

        return $groups.ToArray()
    }

    $applicationGroups = [System.Collections.Generic.List[object]]::new()
    $convertApplicationGroupRecord = {
        param(
            [Parameter(Mandatory)]
            [pscustomobject]$GroupRecord
        )

        $applications = [System.Collections.Generic.List[object]]::new()
        $applicationValue = if ($GroupRecord.PSObject.Properties.Name -contains 'Apps') { $GroupRecord.Apps } else { $null }
        if ($applicationValue -is [string]) {
            $applicationValue = ConvertFrom-PurviewJsonValue -Value $applicationValue
        }

        foreach ($application in @($applicationValue)) {
            if ($null -ne $application) {
                $applications.Add([pscustomobject]$application)
            }
        }

        $groupHash = [ordered]@{}
        foreach ($property in @($GroupRecord.PSObject.Properties)) {
            if ($property.Name -eq 'Apps') {
                $groupHash[$property.Name] = $applications.ToArray()
                continue
            }

            $groupHash[$property.Name] = $property.Value
        }

        return [pscustomobject]$groupHash
    }

    $pswsApplicationGroups = $record.PSObject.Properties['DlpAppGroupsPsws']
    if ($null -ne $pswsApplicationGroups -and $null -ne $pswsApplicationGroups.Value -and @($pswsApplicationGroups.Value).Count -gt 0) {
        foreach ($item in @($pswsApplicationGroups.Value)) {
            $parsedItem = ConvertFrom-PurviewJsonValue -Value $item
            if ($null -ne $parsedItem) {
                $applicationGroups.Add((& $convertApplicationGroupRecord -GroupRecord $parsedItem))
            }
        }
    }
    elseif ($record.PSObject.Properties.Name -contains 'DlpAppGroups' -and -not [string]::IsNullOrWhiteSpace([string]$record.DlpAppGroups)) {
        foreach ($group in @(ConvertFrom-PurviewJsonValue -Value $record.DlpAppGroups)) {
            if ($null -ne $group) {
                $applicationGroups.Add((& $convertApplicationGroupRecord -GroupRecord $group))
            }
        }
    }

    $endpointSettings = ConvertFrom-PurviewEndpointDlpSettingsRecord -Record $record -AllowSingleton:$AllowSingletonEndpointDlpSettings

    $printerGroups = & $getGroupCollection -PswsProperty 'DlpPrinterGroupsPsws' -GroupedProperty 'DlpPrinterGroups' -CollectionProperty 'printers'
    $removableMediaGroups = & $getGroupCollection -PswsProperty 'DlpRemovableMediaGroupsPsws' -GroupedProperty 'DlpRemovableMediaGroups' -CollectionProperty 'removableMedia'
    $hasWritableSettings = $endpointSettings.IsUsable
    try {
        $networkShareGroups = @(& $getGroupCollection -PswsProperty 'DlpNetworkShareGroupsPsws' -GroupedProperty 'DlpNetworkShareGroups')
        # The general parser skips blank entries. A replacement write must preserve every source group.
        $source = $record.DlpNetworkShareGroupsPsws
        if ($null -ne $source -and ($source -isnot [array] -or $source.Count -ne $networkShareGroups.Count)) {
            $hasWritableSettings = $false
        }
        foreach ($group in $networkShareGroups) {
            if ($group.groupName -isnot [string] -or [string]::IsNullOrWhiteSpace($group.groupName)) {
                $hasWritableSettings = $false
            }
        }
    }
    catch {
        # Readers verify the original record. Never write back an empty list after a parse failure.
        Remove-PurviewRequestErrorRecord -Record $_
        $networkShareGroups = @()
        $hasWritableSettings = $false
    }
    $fileExtensionGroups = & $getGroupCollection -PswsProperty 'DlpExtensionGroupsPsws' -GroupedProperty 'DlpExtensionGroups' -CollectionProperty 'extensions'

    return [pscustomobject][ordered]@{
        Response               = $response
        Record                 = $record
        EndpointDlpSettings    = $endpointSettings.Rows
        HasWritableEndpointDlpSettings = $hasWritableSettings
        OriginalEndpointDlpPswsRows = $endpointSettings.OriginalPswsRows
        ApplicationGroups      = $applicationGroups.ToArray()
        PrinterGroups          = @($printerGroups)
        RemovableMediaGroups   = @($removableMediaGroups)
        NetworkShareGroups     = $networkShareGroups
        FileExtensionGroups    = @($fileExtensionGroups)
    }
}

function Resolve-PurviewEndpointDlpPathExclusionPlatform {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform
    )

    switch ($Platform) {
        'Windows' {
            return [pscustomobject][ordered]@{
                Platform           = 'Windows'
                SettingName        = 'PathExclusion'
                DefaultSettingName = 'DefaultPathExclusionsEnabled'
                CaseSensitive      = $false
                Comparer           = [System.StringComparer]::OrdinalIgnoreCase
            }
        }
        'Mac' {
            return [pscustomobject][ordered]@{
                Platform           = 'Mac'
                SettingName        = 'MacPathExclusion'
                DefaultSettingName = 'MacDefaultPathExclusionsEnabled'
                CaseSensitive      = $true
                Comparer           = [System.StringComparer]::Ordinal
            }
        }
    }
}

function Test-PurviewNetworkShareGroupEnvelope {
    [OutputType([bool])]
    param($Response, $Record)

    # The shared parser selects the first record and normalizes absent lists.
    # Verify the source before interpreting its normalized array as empty.
    $containers = @('ResultData', 'value' | Where-Object { $response.PSObject.Properties[$_] })
    if ($containers.Count -gt 1) { return $false }
    if ($containers.Count -eq 1) {
        $rows = $response.PSObject.Properties[$containers[0]].Value
        if ($rows -isnot [array] -or $rows.Count -ne 1) { return $false }
    }
    elseif ($response -is [array]) {
        return $false
    }

    foreach ($payload in $response, $Record) {
        if ($payload -is [array]) { continue }
        try {
            Assert-PurviewPolicyCompletion -Payload $payload -ResultCodeMode StrictReport -RecordCount 1 -StrictCounts -Invalid 'Incomplete PolicyConfig inventory.'
        }
        catch {
            Remove-PurviewRequestErrorRecord -Record $_
            return $false
        }
    }

    return $true
}

function Read-PurviewNetworkShareGroupInventory {
    param($Response, $Record)

    if (-not (Test-PurviewNetworkShareGroupEnvelope -Response $Response -Record $Record)) { return $null }
    $psws = $Record.DlpNetworkShareGroupsPsws
    $json = $Record.DlpNetworkShareGroups
    if ($psws -isnot [array] -or $json -isnot [string]) { return $null }

    # Compare all fields before projecting any rows. Normalize only GUID spelling
    # on temporary JSON nodes, keeping the original decoded PSWS group for Raw.
    $options = [System.Text.Json.JsonDocumentOptions]@{ AllowDuplicateProperties = $false }
    $ids = [Collections.Generic.HashSet[guid]]::new()
    $groups = [Collections.Generic.List[object]]::new()
    try {
        $root = [System.Text.Json.Nodes.JsonNode]::Parse($json, $null, $options)
        if ($root -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
        $items = $root['groups']
        if ($items -isnot [System.Text.Json.Nodes.JsonArray] -or $items.Count -ne $psws.Count) { return $null }

        for ($index = 0; $index -lt $psws.Count; $index++) {
            if ($psws[$index] -isnot [string]) { return $null }
            $left = [System.Text.Json.Nodes.JsonNode]::Parse($psws[$index], $null, $options)
            $right = $items[$index]
            foreach ($node in $left, $right) {
                if ($node -isnot [System.Text.Json.Nodes.JsonObject]) { return $null }
                $id = [guid]::Empty
                if (-not [guid]::TryParse($node['groupId'].GetValue[string](), [ref]$id) -or $id -eq [guid]::Empty) {
                    return $null
                }
                $node['groupId'] = [System.Text.Json.Nodes.JsonValue]::Create($id.ToString())
            }
            if (-not $ids.Add($id) -or -not [System.Text.Json.Nodes.JsonNode]::DeepEquals($left, $right)) {
                return $null
            }

            $group = ConvertFrom-Json -InputObject $psws[$index] -DateKind String -NoEnumerate -ErrorAction Stop
            if ($group.groupName -isnot [string] -or [string]::IsNullOrWhiteSpace($group.groupName) -or
                $group.networkPaths -isnot [array]) { return $null }
            foreach ($path in $group.networkPaths) {
                if ($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path)) { return $null }
            }
            $groups.Add($group)
        }
        return ,$groups.ToArray()
    }
    catch {
        Remove-PurviewRequestErrorRecord -Record $_
        return $null
    }
}

function ConvertTo-PurviewEndpointDlpNetworkShareGroup {
    param(
        [pscustomobject]$State,
        [string]$Name,
        [string]$Id,
        [AllowNull()][object[]]$NetworkShareGroups
    )

    if (-not $PSBoundParameters.ContainsKey('NetworkShareGroups')) {
        $NetworkShareGroups = $State.NetworkShareGroups
    }
    foreach ($group in $NetworkShareGroups) {
        if (-not [string]::IsNullOrWhiteSpace($Name) -and $group.groupName -ne $Name) { continue }
        if (-not [string]::IsNullOrWhiteSpace($Id) -and [guid]$group.groupId -ne [guid]$Id) { continue }
        [pscustomobject][ordered]@{
            Name         = $group.groupName
            Id           = $group.groupId
            NetworkPaths = $group.networkPaths
            Raw          = $group
        }
    }
}

function Test-PurviewEndpointDlpPathExclusionReadback {
    param(
        [object]$Actual,
        [object]$PlatformMetadata,
        [string[]]$ExpectedPaths
    )

    if (-not (Test-PurviewEndpointDlpSettingsRecord -Record $Actual.Raw)) {
        return $false
    }

    $remaining = [System.Collections.Generic.Dictionary[string, int]]::new($PlatformMetadata.Comparer)
    foreach ($path in $ExpectedPaths) {
        $remaining[$path] = 1 + $remaining[$path]
    }

    foreach ($entry in $Actual.SettingsByName[$PlatformMetadata.SettingName]) {
        $path = [string]$entry.Raw.Value
        if (-not $remaining.ContainsKey($path)) {
            return $false
        }
        if ($remaining[$path] -eq 1) {
            $null = $remaining.Remove($path)
        }
        else {
            $remaining[$path]--
        }
    }

    return $remaining.Count -eq 0
}

function Test-PurviewEndpointDlpScalarReadback {
    param(
        [System.Collections.IDictionary]$SettingsByName,

        [hashtable]$Expected
    )

    foreach ($name in $Expected.Keys) {
        $rows = @()
        if ($null -ne $SettingsByName -and $SettingsByName.Contains($name)) {
            $rows = @($SettingsByName[$name])
        }
        if ($null -eq $Expected[$name]) {
            if ($rows.Count -ne 0) {
                return $false
            }
            continue
        }
        if ($rows.Count -ne 1 -or -not (Test-PurviewEndpointDlpScalarValue -Value $rows[0].Raw.Value -Expected $Expected[$name])) {
            return $false
        }
    }

    return $true
}

function Test-PurviewEndpointDlpScalarValue {
    param(
        [object]$Value,

        [object]$Expected
    )

    $parsed = if ($Expected -is [bool]) {
        ConvertFrom-PurviewBooleanValue $Value
    }
    else {
        ConvertFrom-PurviewIntegerValue $Value
    }

    return $null -ne $parsed -and $parsed -eq $Expected
}

function Test-PurviewEndpointDlpSettingsRecord {
    param(
        [object]$Record
    )

    try {
        $settings = ConvertFrom-PurviewEndpointDlpSettingsRecord -Record $Record
    }
    catch {
        return $false
    }

    return $settings.IsUsable
}

function Test-PurviewEndpointDlpUnallowedEntryFilter {
    param(
        [object]$Row,
        [string[]]$Name,
        [string[]]$Executable,
        [switch]$LiteralName
    )

    $matchesName = if ($LiteralName) {
        -not $Name.Count -or $Name -ccontains $Row.Value
    }
    else {
        -not $Name.Count -or ($Name | Where-Object { $Row.Value -like $_ } | Select-Object -First 1)
    }
    $matchesExecutable = -not $Executable.Count -or ($Executable | Where-Object { $Row.Executable -like $_ } | Select-Object -First 1)
    return $matchesName -and $matchesExecutable
}

function Test-PurviewEndpointDlpUnallowedEntryReadback {
    param(
        [object]$Record,
        [object[]]$Expected,
        [string]$RemovedSetting,
        [string[]]$Name,
        [string[]]$Executable,
        [switch]$LiteralName
    )

    try {
        $settings = ConvertFrom-PurviewEndpointDlpSettingsRecord -Record $Record
    }
    catch {
        return $false
    }

    if (-not $settings.IsUsable) {
        return $false
    }

    $jsonOptions = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 128 }
    $matchesProperties = {
        param($Row, $Entry)

        foreach ($property in $Entry.PSObject.Properties) {
            if ($property.Name -in 'Setting', 'Value', 'Executable' -or $property.Name -like '@odata.*') {
                continue
            }

            $actual = $Row.PSObject.Properties[$property.Name]
            if ($null -eq $actual) {
                return $false
            }
            if ($property.Name -eq 'FfeEnabled') {
                $expectedFlag = ConvertFrom-PurviewBooleanValue $property.Value
                if ($null -eq $expectedFlag -or -not (Test-PurviewEndpointDlpScalarValue -Value $actual.Value -Expected $expectedFlag)) {
                    return $false
                }
                continue
            }

            $expectedJson = ConvertTo-Json -InputObject $property.Value -Depth 100 -Compress
            $actualJson = ConvertTo-Json -InputObject $actual.Value -Depth 100 -Compress
            $expectedNode = [System.Text.Json.Nodes.JsonNode]::Parse($expectedJson, $null, $jsonOptions)
            $actualNode = [System.Text.Json.Nodes.JsonNode]::Parse($actualJson, $null, $jsonOptions)
            if (-not [System.Text.Json.Nodes.JsonNode]::DeepEquals($expectedNode, $actualNode)) {
                return $false
            }
        }
        return $true
    }

    $restrictionNames = 'UnallowedApp', 'UnallowedBrowser'
    $remaining = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Expected) {
        if ($row.Setting -in $restrictionNames) {
            $remaining.Add($row)
        }
    }

    foreach ($row in $settings.Rows) {
        if ($row.Setting -notin $restrictionNames) {
            continue
        }

        if ($RemovedSetting -eq $row.Setting -and
            (Test-PurviewEndpointDlpUnallowedEntryFilter -Row $row -Name $Name -Executable $Executable -LiteralName:$LiteralName)) {
            return $false
        }

        $matchIndex = -1
        for ($index = 0; $index -lt $remaining.Count; $index++) {
            $entry = $remaining[$index]
            if ($row.Setting -eq $entry.Setting -and $row.Value -ceq $entry.Value -and $row.Executable -eq $entry.Executable -and
                (& $matchesProperties $row $entry)) {
                $matchIndex = $index
                break
            }
        }
        if ($matchIndex -lt 0) {
            return $false
        }
        $remaining.RemoveAt($matchIndex)
    }

    return $remaining.Count -eq 0
}

function Wait-PurviewPolicyConfigReadback {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$Read,

        [Parameter(Mandatory)]
        [Alias('Matches')]
        [scriptblock]$Predicate,

        [Parameter(Mandatory)]
        [string]$SettingName,

        [string]$ErrorId = 'PurviewEndpointDlpWriteUnconfirmed',

        [object]$Epoch,

        [object]$ConnectionRevision
    )

    $delays = @(0, 1, 2, 2, 2)
    $guard = @{ Epoch = $Epoch; ConnectionRevision = $ConnectionRevision; AfterDispatch = $true }
    foreach ($delay in $delays) {
        if ($delay -gt 0) {
            Start-Sleep -Seconds $delay
        }
        Assert-PurviewConnectionNotDisconnected @guard
        try {
            $saved = & $Read
        }
        catch {
            Assert-PurviewConnectionNotDisconnected @guard
            if ($_.FullyQualifiedErrorId -match '^PurviewPortal(Disconnected|ConnectionChanged)') {
                throw
            }
            continue
        }
        Assert-PurviewConnectionNotDisconnected @guard

        if (& $Predicate $saved) {
            return $saved
        }
    }

    $exception = [System.InvalidOperationException]::new(
        "Purview PolicyConfig readback could not confirm the requested $SettingName change after $($delays.Count) attempts. Check the setting in Purview before retrying."
    )
    $ErrorActionPreference = 'Stop'
    throw [System.Management.Automation.ErrorRecord]::new($exception, $ErrorId, 'InvalidResult', $null)
}
