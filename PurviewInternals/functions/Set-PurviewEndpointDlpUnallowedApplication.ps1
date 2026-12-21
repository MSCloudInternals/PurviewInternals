function Set-PurviewEndpointDlpUnallowedApplication {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Name,

        [Parameter(Mandatory)]
        [string[]]$Executable,

        [string]$TenantId,

        [switch]$PassThru
    )

    if ($Name.Count -ne $Executable.Count) {
        throw "-Name and -Executable must contain the same number of values. Received $($Name.Count) name value(s) and $($Executable.Count) executable value(s)."
    }

    $requestedByName = [ordered]@{}
    for ($index = 0; $index -lt $Name.Count; $index++) {
        $resolvedName = $Name[$index]
        $resolvedExecutable = $Executable[$index]

        if ([string]::IsNullOrWhiteSpace($resolvedName)) {
            throw 'Application names cannot be empty.'
        }

        if ([string]::IsNullOrWhiteSpace($resolvedExecutable)) {
            throw 'Application executable names cannot be empty.'
        }

        $requestedByName[$resolvedName] = [pscustomobject][ordered]@{
            Value      = $resolvedName
            Executable = $resolvedExecutable
            Setting    = 'UnallowedApp'
            FfeEnabled = 'false'
        }
    }

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $mutation = Get-PurviewEndpointDlpUnallowedEntryMutation -Rows $state.EndpointDlpSettings -SettingName 'UnallowedApp' -Requested $requestedByName
    $updatedSettings = $mutation.Rows

    if (-not $mutation.Changed) {
        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpUnallowedApplication -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings) -PreserveEndpointDlpWireRows

    if ($PSCmdlet.ShouldProcess(($requestedByName.Keys -join ', '), 'Update Purview endpoint DLP restricted apps')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch

        $saved = Wait-PurviewPolicyConfigReadback -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -SettingName 'endpoint DLP restricted apps' -Read {
            Get-PurviewEndpointDlpSetting -TenantId $TenantId -ErrorAction Stop
        } -Matches {
            param($actual)

            Test-PurviewEndpointDlpUnallowedEntryReadback -Record $actual.Raw -Expected @($updatedSettings)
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
