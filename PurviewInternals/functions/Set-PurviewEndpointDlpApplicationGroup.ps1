function Set-PurviewEndpointDlpApplicationGroup {
    <#
    .SYNOPSIS
    Updates the Endpoint DLP application group in Purview.

    .DESCRIPTION
    Piped applications must match the current group, including order and flags.
    To replace membership, pass the complete list explicitly with -Application.

    .EXAMPLE
    Set-PurviewEndpointDlpApplicationGroup -Name 'Approved finance apps' -Application @{ Name = 'Archive'; ExecutableName = 'archive.exe' } -WhatIf

    Reads the current configuration and previews the change to the Endpoint DLP application group.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Name,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('Applications')]
        [object[]]$Application,

        [string]$Description,

        [string]$TenantId,

        [switch]$PassThru
    )

    begin {
        $explicitApplication = $PSBoundParameters.ContainsKey('Application')
    }

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $normalizedApplications = @($Application | ForEach-Object { ConvertTo-PurviewEndpointDlpApplicationRecord -InputObject $_ } | ForEach-Object { [pscustomobject]$_ })
        $existingGroups = @($state.ApplicationGroups)
        $matchingGroups = @($existingGroups | Where-Object { $_.Name -eq $Name })

        if ($matchingGroups.Count -gt 1) {
            throw "Multiple endpoint DLP application groups matched '$Name'. Use a unique group name."
        }

        if (-not $explicitApplication) {
            if ($matchingGroups.Count -eq 0 -or
                ($PSItem.Id -and $PSItem.Id -ne $matchingGroups[0].Id)) {
                throw 'The piped application group no longer matches an existing group. Refresh it or specify -Application explicitly.'
            }
            $currentApps = @($matchingGroups[0].Apps | ForEach-Object { ConvertTo-PurviewEndpointDlpApplicationRecord -InputObject $_ })
            if ((ConvertTo-Json -InputObject $normalizedApplications -Compress) -cne
                (ConvertTo-Json -InputObject $currentApps -Compress)) {
                throw 'Piped applications differ from or omit existing group members. Specify -Application explicitly to replace the full list.'
            }
        }

        $resolvedDescription = if ($PSBoundParameters.ContainsKey('Description')) { [string]$Description } elseif ($matchingGroups.Count -eq 1 -and $matchingGroups[0].PSObject.Properties.Name -contains 'Description') { [string]$matchingGroups[0].Description } else { '' }

        $updatedGroup = [ordered]@{
            Name        = $Name
            Description = $resolvedDescription
            Apps        = $normalizedApplications
        }

        if ($matchingGroups.Count -eq 1 -and $matchingGroups[0].PSObject.Properties.Name -contains 'Id' -and -not [string]::IsNullOrWhiteSpace([string]$matchingGroups[0].Id)) {
            $updatedGroup['Id'] = [string]$matchingGroups[0].Id
        }

        $currentJson = if ($matchingGroups.Count -eq 1) {
            ConvertTo-PurviewPolicyConfigApplicationGroupPswsString -InputObject $matchingGroups[0]
        }
        else {
            $null
        }

        $updatedJson = ConvertTo-PurviewPolicyConfigApplicationGroupPswsString -InputObject ([pscustomobject]$updatedGroup)
        if ($currentJson -eq $updatedJson) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewEndpointDlpApplicationGroup -Name ([WildcardPattern]::Escape($Name)) -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $updatedGroups = [System.Collections.Generic.List[object]]::new()
        $groupReplaced = $false
        foreach ($group in $existingGroups) {
            if (-not $groupReplaced -and $group.Name -eq $Name) {
                $updatedGroups.Add([pscustomobject]$updatedGroup)
                $groupReplaced = $true
                continue
            }

            $updatedGroups.Add($group)
        }

        if (-not $groupReplaced) {
            $updatedGroups.Add([pscustomobject]$updatedGroup)
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -ApplicationGroups @($updatedGroups)

        if ($PSCmdlet.ShouldProcess($Name, 'Update Purview endpoint DLP application group')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewEndpointDlpApplicationGroup -Name ([WildcardPattern]::Escape($Name)) -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
