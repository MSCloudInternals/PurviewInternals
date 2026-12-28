function Remove-PurviewEndpointDlpUnallowedApplication {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP unallowed application from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpUnallowedApplication -Name 'Archive utility' -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP unallowed application.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipelineByPropertyName)]
        [string[]]$Name,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string[]]$Executable,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $explicitParameters = @($PSBoundParameters.Keys)
        $pipelineParameters = @('Name', 'Executable') | Where-Object { $_ -notin $explicitParameters }
    }

    process {
        # Getter records identify literal entries. Explicit filters still accept wildcards.
        $literalName = 'Name' -in $pipelineParameters
        $nameFilter = if ($literalName) {
            $Name | Where-Object { -not [string]::IsNullOrEmpty($_) }
        }
        else {
            $Name
        }
        $executableFilter = if ('Executable' -in $pipelineParameters) {
            $Executable | Where-Object { -not [string]::IsNullOrEmpty($_) } | ForEach-Object { [WildcardPattern]::Escape($_) }
        }
        else {
            $Executable
        }

        if (-not $nameFilter.Count -and -not $executableFilter.Count) {
            throw 'Provide at least one -Name or -Executable filter.'
        }

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingSettings = @($state.EndpointDlpSettings)

        $updatedSettings = [System.Collections.Generic.List[object]]::new()
        $matchedApplications = [System.Collections.Generic.List[object]]::new()
        foreach ($setting in $existingSettings) {
            if ($null -eq $setting -or -not ($setting.PSObject.Properties.Name -contains 'Setting') -or [string]::IsNullOrWhiteSpace([string]$setting.Setting)) {
                $updatedSettings.Add($setting)
                continue
            }

            if ([string]$setting.Setting -ne 'UnallowedApp') {
                $updatedSettings.Add($setting)
                continue
            }

            if (Test-PurviewEndpointDlpUnallowedEntryFilter -Row $setting -Name $nameFilter -Executable $executableFilter -LiteralName:$literalName) {
                $matchedApplications.Add($setting)
                continue
            }

            $updatedSettings.Add($setting)
        }

        if ($matchedApplications.Count -eq 0) {
            throw 'No endpoint DLP restricted apps matched the supplied filters.'
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings) -ClearPlaceholderOnlyEndpointDlpSettings

        if ($PSCmdlet.ShouldProcess(($matchedApplications.Value -join ', '), 'Remove Purview endpoint DLP restricted apps')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

            $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'endpoint DLP restricted apps' -Read {
                Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
            } -Matches {
                param($actual)

                Test-PurviewEndpointDlpUnallowedEntryReadback -Record $actual.Raw -Expected @($updatedSettings) -RemovedSetting 'UnallowedApp' -Name $nameFilter -Executable $executableFilter -LiteralName:$literalName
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
}
