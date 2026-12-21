function Set-PurviewEndpointDlpUnallowedBrowser {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Name,

        [Parameter(Mandatory)]
        [string[]]$Executable,

        [string]$TenantId,

        [switch]$PassThru
    )

    if ($Name.Count -ne $Executable.Count) {
        throw "-Name and -Executable must contain the same number of values. Received $($Name.Count) name value(s) and $($Executable.Count) executable value(s)."
    }

    $requestedBrowsersByName = [ordered]@{}
    foreach ($index in 0..($Name.Count - 1)) {
        $resolvedName = [string]$Name[$index]
        $resolvedExecutable = [string]$Executable[$index]

        if ([string]::IsNullOrWhiteSpace($resolvedName)) {
            throw 'Browser names cannot be empty.'
        }

        if ([string]::IsNullOrWhiteSpace($resolvedExecutable)) {
            throw 'Browser executable names cannot be empty.'
        }

        $requestedBrowsersByName[$resolvedName] = [pscustomobject][ordered]@{
            Value      = $resolvedName
            Setting    = 'UnallowedBrowser'
            Executable = $resolvedExecutable
        }
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $remainingBrowsersByName = [ordered]@{}
    foreach ($browserName in $requestedBrowsersByName.Keys) {
        $remainingBrowsersByName[$browserName] = $requestedBrowsersByName[$browserName]
    }

    $emittedBrowserNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
            $updatedSettings.Add($setting)
            continue
        }

        if ([string]$setting.Setting -ne 'UnallowedBrowser') {
            $updatedSettings.Add($setting)
            continue
        }

        $existingName = [string]$setting.Value
        if ($remainingBrowsersByName.Contains($existingName)) {
            $updatedSettings.Add($remainingBrowsersByName[$existingName])
            $remainingBrowsersByName.Remove($existingName)
            $null = $emittedBrowserNames.Add($existingName)
            continue
        }

        if ($emittedBrowserNames.Contains($existingName)) {
            continue
        }

        $updatedSettings.Add($setting)
        $null = $emittedBrowserNames.Add($existingName)
    }

    foreach ($browserName in $remainingBrowsersByName.Keys) {
        $updatedSettings.Add($remainingBrowsersByName[$browserName])
    }

    $existingBrowsers = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq 'UnallowedBrowser' } | ForEach-Object {
            [pscustomobject][ordered]@{
                Name       = [string]$_.Value
                Executable = if ($_.PSObject.Properties.Name -contains 'Executable') { [string]$_.Executable } else { $null }
            }
        })
    $updatedBrowsers = @($updatedSettings | Where-Object {
            $null -ne $_ -and
            $_.PSObject.Properties.Name -contains 'Setting' -and
            [string]$_.Setting -eq 'UnallowedBrowser'
        } | ForEach-Object {
            [pscustomobject][ordered]@{
                Name       = [string]$_.Value
                Executable = if ($_.PSObject.Properties.Name -contains 'Executable') { [string]$_.Executable } else { $null }
            }
        })

    $isChanged = $existingBrowsers.Count -ne $updatedBrowsers.Count
    if (-not $isChanged) {
        foreach ($index in 0..($existingBrowsers.Count - 1)) {
            if (
                ([string]$existingBrowsers[$index].Name -ne [string]$updatedBrowsers[$index].Name) -or
                ([string]$existingBrowsers[$index].Executable -ne [string]$updatedBrowsers[$index].Executable)
            ) {
                $isChanged = $true
                break
            }
        }
    }

    if (-not $isChanged) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpUnallowedBrowser -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess(($requestedBrowsersByName.Keys -join ', '), 'Update Purview endpoint DLP unallowed browsers')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'endpoint DLP unallowed browsers' -Read {
            Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
        } -Matches {
            param($actual)

            Test-PurviewEndpointDlpUnallowedEntryReadback -Record $actual.Raw -Actual $actual.UnallowedBrowsers -Requested @($requestedBrowsersByName.Values)
        }
        if ($PassThru) {
            return $saved.UnallowedBrowsers
        }
        return
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpUnallowedBrowser -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
