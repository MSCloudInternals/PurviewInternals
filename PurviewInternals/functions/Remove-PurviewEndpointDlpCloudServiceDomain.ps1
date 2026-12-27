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

        $matchedDomains = [System.Collections.Generic.List[string]]::new()
        $updatedSettings = @(foreach ($row in $existingSettings) {
            if ($row.Setting -eq 'CloudAppRestrictionList') {
                $name = Resolve-PurviewCloudServiceDomain -Value $row.Value
                if ([string]::IsNullOrWhiteSpace($name)) { throw 'Unreadable cloud service domain in PolicyConfig.' }
                $matched = $false
                foreach ($pattern in $patterns) {
                    if ($name -like $pattern) {
                        $matchedDomains.Add($name)
                        $matched = $true
                        break
                    }
                }
                if ($matched) { continue }
            }
            $row
        })
        if ($matchedDomains.Count -eq 0) {
            throw "No endpoint DLP cloud service domains matched '$($Domain -join ', ')'."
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
