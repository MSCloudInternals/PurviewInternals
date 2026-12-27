function Remove-PurviewEndpointDlpApplicationGroup {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP application group from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpApplicationGroup -Name 'Approved finance apps' -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP application group.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([object])]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string]$Name,

        [string]$TenantId
    )

    begin {
        $nameIsExplicit = $PSBoundParameters.ContainsKey('Name')
    }

    process {
        $disconnectEpoch = $script:purviewDisconnectEpoch
        $connectionRevision = $script:purviewConnectionRevision
        $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
        $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
        Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
        $existingGroups = @($state.ApplicationGroups)
        $matchingGroups = @($existingGroups | Where-Object {
            if ($nameIsExplicit) { $_.Name -like $Name } else { $_.Name -eq $Name }
        })

        if ($matchingGroups.Count -eq 0) {
            throw "No endpoint DLP application groups matched '$Name'."
        }

        if ($matchingGroups.Count -gt 1) {
            throw "Multiple endpoint DLP application groups matched '$Name'. Use a more specific name."
        }

        $updatedGroups = @($existingGroups | Where-Object { $_.Name -ne $matchingGroups[0].Name })
        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -ApplicationGroups @($updatedGroups)

        if ($PSCmdlet.ShouldProcess([string]$matchingGroups[0].Name, 'Remove Purview endpoint DLP application group')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }
    }
}
