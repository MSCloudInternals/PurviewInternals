function Set-PurviewEndpointDlpUnallowedApplication {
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

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $existingApplicationsByName = @{}
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]$setting.Setting -ne 'UnallowedApp') {
            continue
        }

        $existingApplicationsByName[[string]$setting.Value] = $setting
    }

    $requestedApplicationsByName = [ordered]@{}
    foreach ($index in 0..($Name.Count - 1)) {
        $resolvedName = [string]$Name[$index]
        $resolvedExecutable = [string]$Executable[$index]

        if ([string]::IsNullOrWhiteSpace($resolvedName)) {
            throw 'Application names cannot be empty.'
        }

        if ([string]::IsNullOrWhiteSpace($resolvedExecutable)) {
            throw 'Application executable names cannot be empty.'
        }

        $existingApplication = if ($existingApplicationsByName.ContainsKey($resolvedName)) { $existingApplicationsByName[$resolvedName] } else { $null }
        $updatedApplication = [ordered]@{
            Value      = $resolvedName
            Executable = $resolvedExecutable
            Setting    = 'UnallowedApp'
        }

        if ($null -ne $existingApplication) {
            foreach ($property in $existingApplication.PSObject.Properties) {
                if (-not $updatedApplication.Contains($property.Name)) {
                    $updatedApplication[$property.Name] = $property.Value
                }
            }
        }
        else {
            $updatedApplication['FfeEnabled'] = 'false'
        }

        $requestedApplicationsByName[$resolvedName] = [pscustomobject]$updatedApplication
    }

    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $remainingApplicationsByName = [ordered]@{}
    foreach ($applicationName in $requestedApplicationsByName.Keys) {
        $remainingApplicationsByName[$applicationName] = $requestedApplicationsByName[$applicationName]
    }

    $emittedApplicationNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
            $updatedSettings.Add($setting)
            continue
        }

        if ([string]$setting.Setting -ne 'UnallowedApp') {
            $updatedSettings.Add($setting)
            continue
        }

        $existingName = [string]$setting.Value
        if ($remainingApplicationsByName.Contains($existingName)) {
            $updatedSettings.Add($remainingApplicationsByName[$existingName])
            $remainingApplicationsByName.Remove($existingName)
            $null = $emittedApplicationNames.Add($existingName)
            continue
        }

        if ($emittedApplicationNames.Contains($existingName)) {
            continue
        }

        $updatedSettings.Add($setting)
        $null = $emittedApplicationNames.Add($existingName)
    }

    foreach ($applicationName in $remainingApplicationsByName.Keys) {
        $updatedSettings.Add($remainingApplicationsByName[$applicationName])
    }

    $existingApplications = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq 'UnallowedApp' } | ForEach-Object {
            [pscustomobject][ordered]@{
                Name       = [string]$_.Value
                Executable = if ($_.PSObject.Properties.Name -contains 'Executable') { [string]$_.Executable } else { $null }
                FfeEnabled = if ($_.PSObject.Properties.Name -contains 'FfeEnabled') { [string]$_.FfeEnabled } else { $null }
            }
        })
    $updatedApplications = @($updatedSettings | Where-Object {
            $null -ne $_ -and
            $_.PSObject.Properties.Name -contains 'Setting' -and
            [string]$_.Setting -eq 'UnallowedApp'
        } | ForEach-Object {
            [pscustomobject][ordered]@{
                Name       = [string]$_.Value
                Executable = if ($_.PSObject.Properties.Name -contains 'Executable') { [string]$_.Executable } else { $null }
                FfeEnabled = if ($_.PSObject.Properties.Name -contains 'FfeEnabled') { [string]$_.FfeEnabled } else { $null }
            }
        })

    $isChanged = $existingApplications.Count -ne $updatedApplications.Count
    if (-not $isChanged) {
        foreach ($index in 0..($existingApplications.Count - 1)) {
            if (
                ([string]$existingApplications[$index].Name -ne [string]$updatedApplications[$index].Name) -or
                ([string]$existingApplications[$index].Executable -ne [string]$updatedApplications[$index].Executable) -or
                ([string]$existingApplications[$index].FfeEnabled -ne [string]$updatedApplications[$index].FfeEnabled)
            ) {
                $isChanged = $true
                break
            }
        }
    }

    if (-not $isChanged) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpUnallowedApplication -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess(($requestedApplicationsByName.Keys -join ', '), 'Update Purview endpoint DLP restricted apps')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'endpoint DLP restricted apps' -Read {
            Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
        } -Matches {
            param($actual)

            Test-PurviewEndpointDlpUnallowedEntryReadback -Record $actual.Raw -Actual $actual.UnallowedApps -Requested @($requestedApplicationsByName.Values)
        }
        if ($PassThru) {
            return $saved.UnallowedApps
        }
        return
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpUnallowedApplication -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
