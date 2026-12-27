function Set-PurviewEndpointDlpCloudServiceDomain {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP cloud service domain in Purview.

    .PARAMETER RestrictionMode
    Changes the mode for the entire list, including previously configured domains.

    .EXAMPLE
    Set-PurviewEndpointDlpCloudServiceDomain -Domain 'files.example.com' -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP cloud service domain.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('ServiceDomain')]
        [string[]]$Domain,

        [ValidateSet('Block', 'Allow')]
        [string]$RestrictionMode,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

        $modes = @($existingSettings | Where-Object Setting -eq 'CloudAppMode')
        if ($modes.Count -gt 1 -or ($modes.Count -and ($modes[0].Value -isnot [string] -or
            [string]::IsNullOrWhiteSpace($modes[0].Value)))) {
            throw 'Expected a single readable cloud restriction mode.'
        }
        $existingMode = if ($modes.Count) { $modes[0].Value }
        $resolvedMode = if ($PSBoundParameters.ContainsKey('RestrictionMode')) { $RestrictionMode } else { $existingMode ?? 'Block' }

        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($row in $existingSettings) {
            if ($row.Setting -ne 'CloudAppRestrictionList') { continue }
            $name = Resolve-PurviewCloudServiceDomain -Value $row.Value
            if ([string]::IsNullOrWhiteSpace($name)) { throw 'Unreadable cloud service domain in PolicyConfig.' }
            $null = $seen.Add($name)
        }
        $requestedDomains = @($Domain | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($requestedDomains.Count -eq 0) {
            throw 'Provide at least one cloud service domain.'
        }
        $additions = @($requestedDomains | Where-Object { $seen.Add($_) })
        if ($existingMode -eq $resolvedMode -and $additions.Count -eq 0) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpCloudServiceDomain -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        # Keep original row references so the serializer can reuse their exact PSWS strings.
        $updatedSettings = @(foreach ($row in $existingSettings) {
            if ($row.Setting -eq 'CloudAppMode' -and $existingMode -ne $resolvedMode) {
                $row = $row.PSObject.Copy()
                $row.Value = $resolvedMode
            }
            $row
        })
        if (-not $modes.Count) {
            $updatedSettings += [pscustomobject]@{ Value = $resolvedMode; Setting = 'CloudAppMode' }
        }
        $updatedSettings += @(foreach ($name in $additions) {
            [pscustomobject]@{ Value = $name; Setting = 'CloudAppRestrictionList' }
        })

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        $action = "Update Purview endpoint DLP cloud service domains (mode $($existingMode ?? 'unset') -> $resolvedMode across $($seen.Count) domains)"
        if ($PSCmdlet.ShouldProcess(($requestedDomains -join ', '), $action)) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpCloudServiceDomain -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
