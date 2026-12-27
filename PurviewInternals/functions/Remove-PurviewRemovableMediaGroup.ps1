function Remove-PurviewRemovableMediaGroup {
    <#
    .SYNOPSIS
    Removes the specified removable media group from Purview.

    .EXAMPLE
    Remove-PurviewRemovableMediaGroup -Name 'Managed storage' -WhatIf

    Reads the current configuration and previews removal of the removable media group.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Name,

        [string]$TenantId
    )

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingGroups = @($state.RemovableMediaGroups)
        $matchingGroups = @($existingGroups | Where-Object { $_.groupName -eq $Name })

        if ($matchingGroups.Count -eq 0) {
            throw "Purview endpoint DLP removable media group '$Name' was not found."
        }

        if ($matchingGroups.Count -gt 1) {
            throw "Multiple endpoint DLP removable media groups matched '$Name'. Use a unique group name."
        }

        $remainingGroups = @($existingGroups | Where-Object { $_.groupName -ne $Name })
        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -RemovableMediaGroups @($remainingGroups)

        if ($PSCmdlet.ShouldProcess($Name, 'Remove Purview endpoint DLP removable media group')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }
    }
}
