function Remove-PurviewEndpointDlpPathExclusion {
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
    $requestedPatterns = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Path) {
        $resolvedPattern = [string]$item
        if ([string]::IsNullOrWhiteSpace($resolvedPattern)) {
            throw 'Path exclusions cannot be empty.'
        }

        $requestedPatterns.Add($resolvedPattern.Trim())
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $existingSettings = @($state.Record.EndpointDlpGlobalSettingsPsws | ForEach-Object {
            if ($_ -is [string]) {
                ConvertFrom-PurviewJsonValue -Value $_
            }
            else {
                $_
            }
        })

    $existingPaths = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq $platformMetadata.SettingName } | ForEach-Object { [string]$_.Value } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $matchedPathSet = [System.Collections.Generic.HashSet[string]]::new($platformMetadata.Comparer)
    $matchedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($existingPath in $existingPaths) {
        foreach ($pattern in $requestedPatterns) {
            $isMatch = if ($platformMetadata.CaseSensitive) { $existingPath -clike $pattern } else { $existingPath -like $pattern }
            if ($isMatch) {
                if ($matchedPathSet.Add($existingPath)) {
                    $matchedPaths.Add($existingPath)
                }

                break
            }
        }
    }

    if ($matchedPaths.Count -eq 0) {
        throw "No endpoint DLP $($platformMetadata.Platform) path exclusions matched '$((@($requestedPatterns) -join ', '))'."
    }

    $updatedSettings = [System.Collections.Generic.List[object]]::new()
    foreach ($setting in $existingSettings) {
        if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
            $updatedSettings.Add($setting)
            continue
        }

        if ([string]$setting.Setting -eq $platformMetadata.SettingName) {
            $currentPath = [string]$setting.Value
            if (-not [string]::IsNullOrWhiteSpace($currentPath) -and $matchedPathSet.Contains($currentPath)) {
                continue
            }
        }

        $updatedSettings.Add($setting)
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

    if ($PSCmdlet.ShouldProcess((@($matchedPaths) -join ', '), "Remove Purview endpoint DLP $($platformMetadata.Platform) path exclusions")) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        return Get-PurviewEndpointDlpPathExclusion -Platform $Platform -TenantId $TenantId
    }
}
