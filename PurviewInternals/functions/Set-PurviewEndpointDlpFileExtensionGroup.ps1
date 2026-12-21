function Set-PurviewEndpointDlpFileExtensionGroup {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [object[]]$Extension,

        [string]$TenantId,

        [switch]$PassThru
    )

    $disconnectEpoch = $script:purviewDisconnectEpoch
    $connectionRevision = $script:purviewConnectionRevision
    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
    $normalizedExtensions = @($Extension | ForEach-Object { ConvertTo-PurviewFileExtensionValue -InputObject $_ })
    $existingGroups = @($state.FileExtensionGroups)
    $matchingGroups = @($existingGroups | Where-Object { $_.groupName -eq $Name })

    if ($matchingGroups.Count -gt 1) {
        throw "Multiple endpoint DLP file extension groups matched '$Name'. Use a unique group name."
    }

    $updatedGroup = [ordered]@{
        groupName  = $Name
        extensions = $normalizedExtensions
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
            $setting = @(Get-PurviewEndpointDlpFileExtensionGroup -Name $Name -TenantId $TenantId)
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
            return $setting
        }

        return
    }

    $updatedGroups = @()
    $groupReplaced = $false
    foreach ($group in $existingGroups) {
        if (-not $groupReplaced -and $group.groupName -eq $Name) {
            $updatedGroups += [pscustomobject]$updatedGroup
            $groupReplaced = $true
            continue
        }

        $updatedGroups += $group
    }

    if (-not $groupReplaced) {
        $updatedGroups += [pscustomobject]$updatedGroup
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -FileExtensionGroups @($updatedGroups)

    if ($PSCmdlet.ShouldProcess($Name, 'Update Purview endpoint DLP file extension group')) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
    }

    if ($PassThru) {
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $setting = @(Get-PurviewEndpointDlpFileExtensionGroup -Name $Name -TenantId $TenantId)
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        return $setting
    }
}
