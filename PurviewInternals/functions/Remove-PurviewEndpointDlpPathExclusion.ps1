function Remove-PurviewEndpointDlpPathExclusion {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP path exclusion from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpPathExclusion -Platform 'Windows' -Path 'C:\Finance\Exports\*' -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP path exclusion.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [ValidateSet('Windows', 'Mac')]
        [string]$Platform,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string[]]$Path,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $pathIsExplicit = $PSBoundParameters.ContainsKey('Path')
    }

    process {
        $platformMetadata = Resolve-PurviewEndpointDlpPathExclusionPlatform -Platform $Platform
        $requestedPatterns = [System.Collections.Generic.List[string]]::new()
        foreach ($item in $Path) {
            $resolvedPattern = [string]$item
            if ([string]::IsNullOrWhiteSpace($resolvedPattern)) {
                throw 'Path exclusions cannot be empty.'
            }

            $pattern = if ($pathIsExplicit) { $resolvedPattern.Trim() } else { [WildcardPattern]::Escape($resolvedPattern) }
            $requestedPatterns.Add($pattern)
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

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

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings) -ClearPlaceholderOnlyEndpointDlpSettings

        if ($PSCmdlet.ShouldProcess((@($matchedPaths) -join ', '), "Remove Purview endpoint DLP $($platformMetadata.Platform) path exclusions")) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            $expectedPaths = @($updatedSettings | Where-Object { $_.Setting -eq $platformMetadata.SettingName } | ForEach-Object { [string]$_.Value })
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
}
