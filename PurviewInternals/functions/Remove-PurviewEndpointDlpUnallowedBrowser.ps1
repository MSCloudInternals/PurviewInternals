function Remove-PurviewEndpointDlpUnallowedBrowser {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object[]])]
    param(
        [string[]]$Name,

        [string[]]$Executable,

        [string]$TenantId,

        [switch]$PassThru
    )

    if (
        (-not $PSBoundParameters.ContainsKey('Name') -or $Name.Count -eq 0) -and
        (-not $PSBoundParameters.ContainsKey('Executable') -or $Executable.Count -eq 0)
    ) {
        throw 'Provide at least one -Name or -Executable filter.'
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $matchedBrowsers = [System.Collections.Generic.List[object]]::new()
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
            $updatedSettings.Add($setting)
            continue
        }

        if ([string]$setting.Setting -ne 'UnallowedBrowser') {
            $updatedSettings.Add($setting)
            continue
        }

        $matchesName = $true
        if ($PSBoundParameters.ContainsKey('Name') -and $Name.Count -gt 0) {
            $matchesName = $false
            foreach ($pattern in $Name) {
                if ([string]$setting.Value -like [string]$pattern) {
                    $matchesName = $true
                    break
                }
            }
        }

        $matchesExecutable = $true
        if ($PSBoundParameters.ContainsKey('Executable') -and $Executable.Count -gt 0) {
            $matchesExecutable = $false
            foreach ($pattern in $Executable) {
                if ([string]$setting.Executable -like [string]$pattern) {
                    $matchesExecutable = $true
                    break
                }
            }
        }

        if ($matchesName -and $matchesExecutable) {
            $matchedBrowsers.Add($setting)
            continue
        }

        $updatedSettings.Add($setting)
    }

    if ($matchedBrowsers.Count -eq 0) {
        throw 'No endpoint DLP unallowed browsers matched the supplied filters.'
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings) -ClearPlaceholderOnlyEndpointDlpSettings

    if ($PSCmdlet.ShouldProcess(($matchedBrowsers.Value -join ', '), 'Remove Purview endpoint DLP unallowed browsers')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'endpoint DLP unallowed browsers' -Read {
            Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
        } -Matches {
            param($actual)

            Test-PurviewEndpointDlpUnallowedEntryReadback -Record $actual.Raw -Requested @($matchedBrowsers) -Removed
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
