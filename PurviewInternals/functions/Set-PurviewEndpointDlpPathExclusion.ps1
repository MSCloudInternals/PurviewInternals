function Set-PurviewEndpointDlpPathExclusion {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP path exclusion in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpPathExclusion -Platform 'Windows' -Path 'C:\Finance\Exports\*' -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP path exclusion.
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

    process {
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

        $existingPaths = @(
            foreach ($row in $existingSettings) {
                if ($row.Setting -eq $platformMetadata.SettingName) {
                    $row.Value
                }
            }
        )
        $seenPaths = [System.Collections.Generic.HashSet[string]]::new([string[]]$existingPaths, $platformMetadata.Comparer)
        $newPaths = @($requestedPaths | Where-Object { $seenPaths.Add($_) })

        if ($newPaths.Count -eq 0) {
            if ($PassThru) {
                return Get-PurviewEndpointDlpPathExclusion -Platform $Platform -TenantId $TenantId
            }

            return
        }

        $updatedSettings = $existingSettings + @(foreach ($pathValue in $newPaths) {
            [pscustomobject][ordered]@{
                Value   = $pathValue
                Setting = $platformMetadata.SettingName
            }
        })

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess((@($requestedPaths) -join ', '), "Update Purview endpoint DLP $($platformMetadata.Platform) path exclusions")) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            $expectedPaths = $existingPaths + $newPaths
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
