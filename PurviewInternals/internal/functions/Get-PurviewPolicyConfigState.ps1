function Get-PurviewPolicyConfigState {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [hashtable]$Headers
    )

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSetting' -TenantId $TenantId -Headers $Headers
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
        $record = if ($response -is [System.Collections.IEnumerable] -and $response -isnot [string]) {
            @($response)[0]
        }
        else {
            $response
        }
    }

    if ($null -eq $record) {
        throw 'Purview PolicyConfig did not include a settings record.'
    }

    if ($hasResultData -or $hasValue) {
        # Any known settings property identifies a record, including an explicitly empty list.
        $settingsProperties = @(
            'EndpointDlpGlobalSettingsPsws', 'EndpointDlpGlobalSettings'
            'DlpAppGroupsPsws', 'DlpAppGroups'
            'DlpPrinterGroupsPsws', 'DlpPrinterGroups'
            'DlpRemovableMediaGroupsPsws', 'DlpRemovableMediaGroups'
            'DlpNetworkShareGroupsPsws', 'DlpNetworkShareGroups'
            'DlpExtensionGroupsPsws', 'DlpExtensionGroups'
            'SiteGroupsPsws', 'SpoQuarantineFileSettings'
            'IsUserBaseDlpAlertAggregationEnabled', 'AggregationTimeWindowForDlpAlerts'
        )
        if (-not ($record.PSObject.Properties.Name | Where-Object { $_ -in $settingsProperties })) {
            throw 'Purview PolicyConfig did not include a settings record.'
        }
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

        $groups = @()
        $pswsGroups = $record.PSObject.Properties[$PswsProperty]
        if ($null -ne $pswsGroups -and $null -ne $pswsGroups.Value -and @($pswsGroups.Value).Count -gt 0) {
            foreach ($item in @($pswsGroups.Value)) {
                $parsedItem = ConvertFrom-PurviewJsonValue -Value $item
                if ($null -ne $parsedItem) {
                    $groups += & $convertGroupRecord -GroupRecord $parsedItem -CollectionProperty $CollectionProperty
                }
            }
        }
        elseif ($record.PSObject.Properties.Name -contains $GroupedProperty -and -not [string]::IsNullOrWhiteSpace([string]$record.$GroupedProperty)) {
            $parsedGroups = ConvertFrom-PurviewJsonValue -Value $record.$GroupedProperty
            foreach ($group in @($parsedGroups.groups)) {
                $groups += & $convertGroupRecord -GroupRecord $group -CollectionProperty $CollectionProperty
            }
        }

        return @($groups)
    }

    $applicationGroups = @()
    $convertApplicationGroupRecord = {
        param(
            [Parameter(Mandatory)]
            [pscustomobject]$GroupRecord
        )

        $applications = @()
        $applicationValue = if ($GroupRecord.PSObject.Properties.Name -contains 'Apps') { $GroupRecord.Apps } else { $null }
        if ($applicationValue -is [string]) {
            $applicationValue = ConvertFrom-PurviewJsonValue -Value $applicationValue
        }

        foreach ($application in @($applicationValue)) {
            if ($null -ne $application) {
                $applications += [pscustomobject]$application
            }
        }

        $groupHash = [ordered]@{}
        foreach ($property in @($GroupRecord.PSObject.Properties)) {
            if ($property.Name -eq 'Apps') {
                $groupHash[$property.Name] = @($applications)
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
                $applicationGroups += & $convertApplicationGroupRecord -GroupRecord $parsedItem
            }
        }
    }
    elseif ($record.PSObject.Properties.Name -contains 'DlpAppGroups' -and -not [string]::IsNullOrWhiteSpace([string]$record.DlpAppGroups)) {
        foreach ($group in @(ConvertFrom-PurviewJsonValue -Value $record.DlpAppGroups)) {
            if ($null -ne $group) {
                $applicationGroups += & $convertApplicationGroupRecord -GroupRecord $group
            }
        }
    }

    $endpointSettings = @()
    $pswsSettings = $record.PSObject.Properties['EndpointDlpGlobalSettingsPsws']
    if ($null -ne $pswsSettings -and $null -ne $pswsSettings.Value -and @($pswsSettings.Value).Count -gt 0) {
        foreach ($item in @($pswsSettings.Value)) {
            $parsedItem = ConvertFrom-PurviewJsonValue -Value $item
            if ($null -ne $parsedItem) {
                $endpointSettings += $parsedItem
            }
        }
    }
    elseif ($record.PSObject.Properties.Name -contains 'EndpointDlpGlobalSettings' -and -not [string]::IsNullOrWhiteSpace([string]$record.EndpointDlpGlobalSettings)) {
        $endpointSettings = @(ConvertFrom-PurviewJsonValue -Value $record.EndpointDlpGlobalSettings)
    }

    $printerGroups = & $getGroupCollection -PswsProperty 'DlpPrinterGroupsPsws' -GroupedProperty 'DlpPrinterGroups' -CollectionProperty 'printers'
    $removableMediaGroups = & $getGroupCollection -PswsProperty 'DlpRemovableMediaGroupsPsws' -GroupedProperty 'DlpRemovableMediaGroups' -CollectionProperty 'removableMedia'
    $networkShareGroups = & $getGroupCollection -PswsProperty 'DlpNetworkShareGroupsPsws' -GroupedProperty 'DlpNetworkShareGroups'
    $fileExtensionGroups = & $getGroupCollection -PswsProperty 'DlpExtensionGroupsPsws' -GroupedProperty 'DlpExtensionGroups' -CollectionProperty 'extensions'

    return [pscustomobject][ordered]@{
        Response               = $response
        Record                 = $record
        EndpointDlpSettings    = @($endpointSettings)
        ApplicationGroups      = @($applicationGroups)
        PrinterGroups          = @($printerGroups)
        RemovableMediaGroups   = @($removableMediaGroups)
        NetworkShareGroups     = @($networkShareGroups)
        FileExtensionGroups    = @($fileExtensionGroups)
    }
}
