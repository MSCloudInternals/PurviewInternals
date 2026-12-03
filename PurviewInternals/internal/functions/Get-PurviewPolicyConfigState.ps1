function Get-PurviewPolicyConfigState {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId,

        [hashtable]$Headers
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

    $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSetting' -TenantId $TenantId -Headers $Headers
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
    $hasWritableEndpointDlpSettings = $false
    $pswsProperty = $record.PSObject.Properties['EndpointDlpGlobalSettingsPsws']
    $fallbackProperty = $record.PSObject.Properties['EndpointDlpGlobalSettings']
    if ($null -ne $pswsProperty -or $null -ne $fallbackProperty) {
        $unreadableSettings = 'Purview PolicyConfig did not include a readable endpoint DLP settings list.'
        $pswsSettings = $pswsProperty.Value
        $fallbackSettings = $fallbackProperty.Value
        $usePsws = $null -ne $pswsSettings -and @($pswsSettings).Count -gt 0
        $settingsRows = $pswsSettings
        if (-not $usePsws) {
            if ($fallbackSettings -is [System.Collections.IList]) {
                $settingsRows = $fallbackSettings
            }
            elseif ($null -ne $fallbackSettings) {
                if ($fallbackSettings -isnot [string]) {
                    throw $unreadableSettings
                }
                if (-not [string]::IsNullOrWhiteSpace($fallbackSettings)) {
                    if (-not $fallbackSettings.TrimStart().StartsWith('[')) {
                        throw $unreadableSettings
                    }
                    $settingsRows = ConvertFrom-Json -InputObject $fallbackSettings -Depth 100 -NoEnumerate -ErrorAction Stop
                }
            }
        }

        if ($settingsRows -isnot [System.Collections.IList]) {
            throw $unreadableSettings
        }
        $hasWritableEndpointDlpSettings = $settingsRows.Count -eq 0
        foreach ($row in $settingsRows) {
            if ($usePsws -and $row -is [string] -and $row.TrimStart().StartsWith('{')) {
                $row = ConvertFrom-PurviewJsonValue -Value $row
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
                $hasWritableEndpointDlpSettings = $true
            }
            $endpointSettings += $row
        }
    }

    $printerGroups = & $getGroupCollection -PswsProperty 'DlpPrinterGroupsPsws' -GroupedProperty 'DlpPrinterGroups' -CollectionProperty 'printers'
    $removableMediaGroups = & $getGroupCollection -PswsProperty 'DlpRemovableMediaGroupsPsws' -GroupedProperty 'DlpRemovableMediaGroups' -CollectionProperty 'removableMedia'
    $networkShareGroups = & $getGroupCollection -PswsProperty 'DlpNetworkShareGroupsPsws' -GroupedProperty 'DlpNetworkShareGroups'
    $fileExtensionGroups = & $getGroupCollection -PswsProperty 'DlpExtensionGroupsPsws' -GroupedProperty 'DlpExtensionGroups' -CollectionProperty 'extensions'

    return [pscustomobject][ordered]@{
        Response               = $response
        Record                 = $record
        EndpointDlpSettings    = @($endpointSettings)
        HasWritableEndpointDlpSettings = $hasWritableEndpointDlpSettings
        ApplicationGroups      = @($applicationGroups)
        PrinterGroups          = @($printerGroups)
        RemovableMediaGroups   = @($removableMediaGroups)
        NetworkShareGroups     = @($networkShareGroups)
        FileExtensionGroups    = @($fileExtensionGroups)
    }
}
