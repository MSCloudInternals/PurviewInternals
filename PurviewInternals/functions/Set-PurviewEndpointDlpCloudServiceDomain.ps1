function Set-PurviewEndpointDlpCloudServiceDomain {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP cloud service domain in Purview.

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

        $existingMode = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq 'CloudAppMode' } | Select-Object -ExpandProperty Value -First 1)[0]
        $resolvedMode = if ($PSBoundParameters.ContainsKey('RestrictionMode')) { $RestrictionMode } elseif (-not [string]::IsNullOrWhiteSpace([string]$existingMode)) { [string]$existingMode } else { 'Block' }

        $existingDomains = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq 'CloudAppRestrictionList' } | ForEach-Object { [string]$_.Value } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $requestedDomains = @($Domain | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($requestedDomains.Count -eq 0) {
            throw 'Provide at least one cloud service domain.'
        }

        $updatedDomains = [System.Collections.Generic.List[string]]::new()
        foreach ($existingDomain in $existingDomains + $requestedDomains) {
            if (-not [string]::IsNullOrWhiteSpace($existingDomain) -and -not $updatedDomains.Contains($existingDomain)) {
                $updatedDomains.Add($existingDomain)
            }
        }

        if (([string]$existingMode -eq $resolvedMode) -and (($existingDomains -join "`n") -eq ($updatedDomains -join "`n"))) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpCloudServiceDomain -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $modeInserted = $false
        $domainsInserted = $false
        foreach ($setting in $existingSettings) {
            if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
                $updatedSettings.Add($setting)
                continue
            }

            switch ([string]$setting.Setting) {
                'CloudAppMode' {
                    if (-not $modeInserted) {
                        $updatedSettings.Add([pscustomobject][ordered]@{
                                Value   = $resolvedMode
                                Setting = 'CloudAppMode'
                            })
                        $modeInserted = $true
                    }

                    if (-not $domainsInserted) {
                        foreach ($domainValue in $updatedDomains) {
                            $updatedSettings.Add([pscustomobject][ordered]@{
                                    Value   = $domainValue
                                    Setting = 'CloudAppRestrictionList'
                                })
                        }

                        $domainsInserted = $true
                    }

                    continue
                }
                'CloudAppRestrictionList' {
                    continue
                }
                default {
                    $updatedSettings.Add($setting)
                }
            }
        }

        if (-not $modeInserted) {
            $updatedSettings.Add([pscustomobject][ordered]@{
                    Value   = $resolvedMode
                    Setting = 'CloudAppMode'
                })
        }

        if (-not $domainsInserted) {
            foreach ($domainValue in $updatedDomains) {
                $updatedSettings.Add([pscustomobject][ordered]@{
                        Value   = $domainValue
                        Setting = 'CloudAppRestrictionList'
                    })
            }
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess(($requestedDomains -join ', '), 'Update Purview endpoint DLP cloud service domains')) {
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
