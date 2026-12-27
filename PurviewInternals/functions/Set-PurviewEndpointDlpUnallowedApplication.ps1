function Set-PurviewEndpointDlpUnallowedApplication {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP unallowed application in Purview.

    .EXAMPLE
    Set-PurviewEndpointDlpUnallowedApplication -Name 'Archive utility' -Executable 'archive.exe' -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP unallowed application.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string[]]$Name,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string[]]$Executable,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        if ($Name.Count -ne $Executable.Count) {
            throw "-Name and -Executable must contain the same number of values. Received $($Name.Count) name value(s) and $($Executable.Count) executable value(s)."
        }

        $requested = @(for ($index = 0; $index -lt $Name.Count; $index++) {
            $resolvedName = $Name[$index]
            $resolvedExecutable = $Executable[$index]

            if ([string]::IsNullOrWhiteSpace($resolvedName)) {
                throw 'Application names cannot be empty.'
            }

            if ([string]::IsNullOrWhiteSpace($resolvedExecutable)) {
                throw 'Application executable names cannot be empty.'
            }

            [pscustomobject][ordered]@{
                Value      = $resolvedName
                Executable = $resolvedExecutable
                Setting    = 'UnallowedApp'
                FfeEnabled = 'false'
            }
        })

        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $mutation = Get-PurviewEndpointDlpUnallowedEntryMutation -Rows $state.EndpointDlpSettings -SettingName 'UnallowedApp' -Requested $requested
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

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -EndpointDlpSettings @($updatedSettings)

        if ($PSCmdlet.ShouldProcess(($Name -join ', '), 'Update Purview endpoint DLP restricted apps')) {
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
}
