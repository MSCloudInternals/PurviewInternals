function Remove-PurviewEndpointDlpFileExtensionGroup {
    <#
    .SYNOPSIS
    Removes the specified Endpoint DLP file extension group from Purview.

    .EXAMPLE
    Remove-PurviewEndpointDlpFileExtensionGroup -Name 'Spreadsheets' -WhatIf

    Reads the current configuration and previews removal of the Endpoint DLP file extension group.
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
        $existingGroups = @($state.FileExtensionGroups)
        $matchingGroups = @($existingGroups | Where-Object {
            if ($nameIsExplicit) { $_.groupName -like $Name } else { $_.groupName -eq $Name }
        })

        if ($matchingGroups.Count -eq 0) {
            throw "No endpoint DLP file extension groups matched '$Name'."
        }

        if ($matchingGroups.Count -gt 1) {
            throw "Multiple endpoint DLP file extension groups matched '$Name'. Use a more specific name."
        }

        $updatedGroups = @($existingGroups | Where-Object { $_.groupName -ne $matchingGroups[0].groupName })
        $parameters = Get-PurviewPolicyConfigMutationParameter -State $state -FileExtensionGroups @($updatedGroups)

        if ($PSCmdlet.ShouldProcess([string]$matchingGroups[0].groupName, 'Remove Purview endpoint DLP file extension group')) {
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision
            $null = Invoke-PurviewAdminApiCommand -CmdletName 'Set-PolicyConfig' -RefererPath '/settings/application-settings/datalossprevention?settingid=EndpointDlpSettings' -ClientPage 'settings_appview@scc-runtime' -TenantId $TenantId -Parameters $parameters -AdditionalHeaders @{ 'x-servicetype' = 'Ucc' }
            Assert-PurviewConnectionNotDisconnected -Epoch $disconnectEpoch -ConnectionRevision $connectionRevision -AfterDispatch
        }
    }
}
