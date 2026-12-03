function Set-PurviewEndpointDlpPathExclusion {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [Parameter(Mandatory)]
        [string[]]$Path,

        [string]$TenantId,

        [switch]$PassThru
    )

    $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
    $requestedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Path) {
        $resolvedPath = [string]$item
        if ([string]::IsNullOrWhiteSpace($resolvedPath)) {
            throw 'Path exclusions cannot be empty.'
        }

        $requestedPaths.Add($resolvedPath.Trim())
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.EndpointDlpSettings)

    $existingPaths = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq $platformMetadata.SettingName } | ForEach-Object { [string]$_.Value } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $seenPaths = [System.Collections.Generic.HashSet[string]]::new($platformMetadata.Comparer)
    $updatedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($candidatePath in ($existingPaths + @($requestedPaths))) {
        if (-not [string]::IsNullOrWhiteSpace([string]$candidatePath) -and $seenPaths.Add([string]$candidatePath)) {
            $updatedPaths.Add([string]$candidatePath)
        }
    }

    $isChanged = $existingPaths.Count -ne $updatedPaths.Count
    if (-not $isChanged) {
        for ($index = 0; $index -lt $existingPaths.Count; $index++) {
            if (-not $platformMetadata.Comparer.Equals([string]$existingPaths[$index], [string]$updatedPaths[$index])) {
                $isChanged = $true
                break
            }
        }
    }

    if (-not $isChanged) {
        if ($PassThru) {
            return Get-PurviewEndpointDlpPathExclusion -Platform $Platform -TenantId $TenantId
        }

        return
    }

    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    $pathsInserted = $false
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
            if (-not $pathsInserted) {
                foreach ($pathValue in $updatedPaths) {
                    $updatedSettings.Add([pscustomobject][ordered]@{
                            Value   = $pathValue
                            Setting = $platformMetadata.SettingName
                        })
                }

                $pathsInserted = $true
            }

            $updatedSettings.Add($setting)
            continue
        }

        if ([string]$setting.Setting -eq $platformMetadata.SettingName) {
            if (-not $pathsInserted) {
                foreach ($pathValue in $updatedPaths) {
                    $updatedSettings.Add([pscustomobject][ordered]@{
                            Value   = $pathValue
                            Setting = $platformMetadata.SettingName
                        })
                }

                $pathsInserted = $true
            }

            continue
        }

        $updatedSettings.Add($setting)
    }

    if (-not $pathsInserted) {
        foreach ($pathValue in $updatedPaths) {
            $updatedSettings.Add([pscustomobject][ordered]@{
                    Value   = $pathValue
                    Setting = $platformMetadata.SettingName
                })
        }
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess((@($requestedPaths) -join ', '), "Update Purview endpoint DLP $($platformMetadata.Platform) path exclusions")) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        $expectedPaths = @($updatedPaths)
        $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName "$($platformMetadata.Platform) endpoint DLP path exclusions" -Read {
            Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
        } -Matches {
            param($actual)

            Test-PurviewEndpointDlpPathExclusionReadback -Actual $actual -PlatformMetadata $platformMetadata -ExpectedPaths $expectedPaths
        }
        if ($PassThru) {
            return ConvertTo-PurviewEndpointDlpPathExclusion -Setting $saved -PlatformMetadata $platformMetadata
        }
        return
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        return Get-PurviewEndpointDlpPathExclusion -Platform $Platform -TenantId $TenantId
    }
}
