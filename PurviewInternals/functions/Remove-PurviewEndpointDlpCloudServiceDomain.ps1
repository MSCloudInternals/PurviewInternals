function Remove-PurviewEndpointDlpCloudServiceDomain {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP cloud service domain from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpCloudServiceDomain -Domain 'files.example.com' -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP cloud service domain.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('ServiceDomain')]
        [string[]]$Domain,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $domainIsExplicit = $PSBoundParameters.ContainsKey('Domain')
    }

    process {
        $patterns = if ($domainIsExplicit) { $Domain } else { $Domain | ForEach-Object { [WildcardPattern]::Escape($_) } }
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

        $existingDomains = @($state.EndpointDlpSettings | Where-Object { $_.Setting -eq 'CloudAppRestrictionList' } | ForEach-Object { [string]$_.Value } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $matchedDomains = [System.Collections.Generic.List[object]]::new()
        foreach ($existingDomain in $existingDomains) {
            foreach ($pattern in $patterns) {
                if ($existingDomain -like $pattern) {
                    $matchedDomains.Add($existingDomain)
                    break
                }
            }
        }

        if ($matchedDomains.Count -eq 0) {
            throw "No endpoint DLP cloud service domains matched '$($Domain -join ', ')'."
        }

        $updatedDomains = @($existingDomains | Where-Object {
                $candidate = [string]$_
                -not @($matchedDomains | Where-Object { $_ -eq $candidate })
            })

        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $domainsInserted = $false
        foreach ($setting in $existingSettings) {
            if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
                $updatedSettings.Add($setting)
                continue
            }

            if ([string]$setting.Setting -eq 'CloudAppRestrictionList') {
                continue
            }

            $updatedSettings.Add($setting)
            if (-not $domainsInserted -and [string]$setting.Setting -eq 'CloudAppMode') {
                foreach ($domainValue in $updatedDomains) {
                    $updatedSettings.Add([pscustomobject][ordered]@{
                            Value   = $domainValue
                            Setting = 'CloudAppRestrictionList'
                        })
                }

                $domainsInserted = $true
            }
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

        if ($PSCmdlet.ShouldProcess(($matchedDomains -join ', '), 'Remove Purview endpoint DLP cloud service domains')) {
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
