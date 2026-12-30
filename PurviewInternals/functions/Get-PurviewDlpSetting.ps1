function Get-PurviewDlpSetting {
    <#
    .SYNOPSIS
    Gets DLP settings from Purview.

    .EXAMPLE
    Get-PurviewDlpSetting

    Returns the DLP configuration used by the portal settings page.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId,

        [switch]$Raw
    )

    $headers = Get-PurviewPageHeader -Page 'EndpointDlp' -TenantId $TenantId
    if ($Raw) {
        $response = Invoke-PurviewRegisteredRoute -Name 'GetDlpSetting' -TenantId $TenantId -Headers $headers -PreserveJsonArray -PreserveJsonDateStrings
        Resolve-PurviewDataInsightsResult -Response $response -Raw
        return
    }

    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers -RequireHttp200
    $verifiedGroups = Read-PurviewNetworkShareGroupInventory -Response $state.Response -Record $state.Record
    $endpointSetting = ConvertTo-PurviewEndpointDlpSetting -State $state
    $applicationGroups = @(ConvertTo-PurviewEndpointDlpApplicationGroup -State $state)
    $printerGroups = @(ConvertTo-PurviewEndpointDlpPrinterGroup -State $state)
    $fileExtensionGroups = @(ConvertTo-PurviewEndpointDlpFileExtensionGroup -State $state)
    $removableMediaGroups = @(ConvertTo-PurviewRemovableMediaGroup -State $state)
    $response = $state.Response

    if ($null -eq $response) {
        $response = [pscustomobject]@{}
    }

    $response | Add-Member -NotePropertyName EndpointDlpSetting -NotePropertyValue $endpointSetting -Force
    $response | Add-Member -NotePropertyName ApplicationGroups -NotePropertyValue $applicationGroups -Force
    $response | Add-Member -NotePropertyName ApplicationGroupCount -NotePropertyValue $applicationGroups.Count -Force
    $response | Add-Member -NotePropertyName PrinterGroups -NotePropertyValue $printerGroups -Force
    $response | Add-Member -NotePropertyName PrinterGroupCount -NotePropertyValue $printerGroups.Count -Force
    $response | Add-Member -NotePropertyName FileExtensionGroups -NotePropertyValue $fileExtensionGroups -Force
    $response | Add-Member -NotePropertyName FileExtensionGroupCount -NotePropertyValue $fileExtensionGroups.Count -Force
    $response | Add-Member -NotePropertyName RemovableMediaGroups -NotePropertyValue $removableMediaGroups -Force
    $response | Add-Member -NotePropertyName RemovableMediaGroupCount -NotePropertyValue $removableMediaGroups.Count -Force
    $networkShareGroups = $null
    $networkShareGroupCount = $null
    if ($null -ne $verifiedGroups) {
        $networkShareGroups = @(ConvertTo-PurviewEndpointDlpNetworkShareGroup -State $state -NetworkShareGroups $verifiedGroups)
        $networkShareGroupCount = $networkShareGroups.Count
    }
    $response | Add-Member -NotePropertyName NetworkShareGroups -NotePropertyValue $networkShareGroups -Force
    $response | Add-Member -NotePropertyName NetworkShareGroupCount -NotePropertyValue $networkShareGroupCount -Force
    $response | Add-Member -NotePropertyName RawPolicyConfig -NotePropertyValue $state.Record -Force

    return $response
}
