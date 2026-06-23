function Set-PurviewEndpointDlpApplicationGroup {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [object[]]$Application,

        [string]$Description,

        [string]$TenantId,

        [switch]$PassThru
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $normalizedApplications = @($Application | ForEach-Object { ConvertTo-PurviewEndpointDlpApplicationRecord -InputObject $_ } | ForEach-Object { [pscustomobject]$_ })
    $existingGroups = @($state.ApplicationGroups)
    $matchingGroups = @($existingGroups | Where-Object { $_.Name -eq $Name })

    if ($matchingGroups.Count -gt 1) {
        throw "Multiple endpoint DLP application groups matched '$Name'. Use a unique group name."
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
            return Get-PurviewEndpointDlpApplicationGroup -Name $Name -TenantId $TenantId
        }

        return
    }

    $updatedGroups = @()
    $groupReplaced = $false
    foreach ($group in $existingGroups) {
        if (-not $groupReplaced -and $group.Name -eq $Name) {
            $updatedGroups += [pscustomobject]$updatedGroup
            $groupReplaced = $true
            continue
        }

        $updatedGroups += $group
    }

    if (-not $groupReplaced) {
        $updatedGroups += [pscustomobject]$updatedGroup
    }

    $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -ApplicationGroups @($updatedGroups)

    if ($PSCmdlet.ShouldProcess($Name, 'Update Purview endpoint DLP application group')) {
        $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
    }

    if ($PassThru) {
        return Get-PurviewEndpointDlpApplicationGroup -Name $Name -TenantId $TenantId
    }
}
