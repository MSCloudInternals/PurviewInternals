function Set-PurviewRemovableMediaGroup {
    <#
    .SYNOPSIS
    Updates the removable media group in Purview.

    .EXAMPLE
    Set-PurviewRemovableMediaGroup -Name 'Managed storage' -RemovableMedia @{ Alias = 'Finance USB'; SerialNumberId = 'USB-001' } -WhatIf

    Reads the current configuration and previews the change to the removable media group.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Name,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [object[]]$RemovableMedia,

        [string]$TenantId,

        [switch]$PassThru
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingGroups = @($state.RemovableMediaGroups)
        $matchingGroups = @($existingGroups | Where-Object { $_.groupName -eq $Name })

        $getComparableRemovableMediaJson = {
            param(
                [Parameter(Mandatory)]
                [object]$InputObject
            )

            $comparison = [ordered]@{}
            if ($InputObject -is [System.Collections.IDictionary]) {
                foreach ($key in @($InputObject.Keys)) {
                    if ([string]$key -ceq 'primaryId') {
                        continue
                    }

                    $comparison[[string]$key] = $InputObject[$key]
                }
            }
            else {
                foreach ($property in @($InputObject.PSObject.Properties)) {
                    if ($property.Name -ceq 'primaryId') {
                        continue
                    }

                    $comparison[$property.Name] = $property.Value
                }
            }

            return ($comparison | ConvertTo-Json -Depth 20 -Compress)
        }

        $existingRemovableMedia = if ($matchingGroups.Count -eq 1) {
            @($matchingGroups[0].removableMedia)
        }
        else {
            @()
        }

        $normalizedRemovableMedia = foreach ($item in @($RemovableMedia | ForEach-Object { ConvertTo-PurviewRemovableMediaRecord -InputObject $_ })) {
            if ($item.Contains('primaryId')) {
                [pscustomobject]$item
                continue
            }

            $comparisonJson = & $getComparableRemovableMediaJson -InputObject $item
            $matchingExistingItem = @($existingRemovableMedia | Where-Object {
                    (& $getComparableRemovableMediaJson -InputObject $_) -eq $comparisonJson
                } | Select-Object -First 1)

            if ($matchingExistingItem.Count -eq 0) {
                $item['primaryId'] = 'RemovableMediaDevices'
            }
            elseif ($matchingExistingItem[0].PSObject.Properties.Name -contains 'primaryId' -and -not [string]::IsNullOrWhiteSpace([string]$matchingExistingItem[0].primaryId)) {
                $item['primaryId'] = [string]$matchingExistingItem[0].primaryId
            }

            [pscustomobject]$item
        }

        if ($matchingGroups.Count -gt 1) {
            throw "Multiple endpoint DLP removable media groups matched '$Name'. Use a unique group name."
        }

        $updatedGroup = [ordered]@{
            groupName      = $Name
            removableMedia = @($normalizedRemovableMedia)
        }

        if ($matchingGroups.Count -eq 1 -and $matchingGroups[0].PSObject.Properties.Name -contains 'groupId' -and -not [string]::IsNullOrWhiteSpace([string]$matchingGroups[0].groupId)) {
            $updatedGroup['groupId'] = [string]$matchingGroups[0].groupId
        }

        $currentJson = if ($matchingGroups.Count -eq 1) {
            ($matchingGroups[0] | ConvertTo-Json -Depth 25 -Compress)
        }
        else {
            $null
        }

        $updatedJson = ($updatedGroup | ConvertTo-Json -Depth 25 -Compress)

        if ($currentJson -eq $updatedJson) {
            if ($PassThru) {
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
                $setting = @(Get-PurviewRemovableMediaGroup -Name ([WildcardPattern]::Escape($Name)) -TenantId $TenantId)
                Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
                return $setting
            }

            return
        }

        $updatedGroups = [System.Collections.Generic.List[object]]::new()
        $groupReplaced = $false
        foreach ($group in $existingGroups) {
            if (-not $groupReplaced -and $group.groupName -eq $Name) {
                $updatedGroups.Add([pscustomobject]$updatedGroup)
                $groupReplaced = $true
                continue
            }

            $updatedGroups.Add($group)
        }

        if (-not $groupReplaced) {
            $updatedGroups.Add([pscustomobject]$updatedGroup)
        }

        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -RemovableMediaGroups @($updatedGroups)

        if ($PSCmdlet.ShouldProcess($Name, 'Update Purview endpoint DLP removable media group')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }

        if ($PassThru) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $setting = @(Get-PurviewRemovableMediaGroup -Name ([WildcardPattern]::Escape($Name)) -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }
    }
}
