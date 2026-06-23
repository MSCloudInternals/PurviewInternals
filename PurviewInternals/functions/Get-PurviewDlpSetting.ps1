function Get-PurviewDlpSetting {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewEndpointDlpPageHeader -TenantId $TenantId
    $state = Get-PurviewPolicyConfigState -TenantId $TenantId -Headers $headers
    $endpointSetting = Get-PurviewEndpointDlpSetting -TenantId $TenantId
    $applicationGroups = @(Get-PurviewEndpointDlpApplicationGroup -TenantId $TenantId)
    $printerGroups = @(Get-PurviewEndpointDlpPrinterGroup -TenantId $TenantId)
    $fileExtensionGroups = @(Get-PurviewEndpointDlpFileExtensionGroup -TenantId $TenantId)
    $removableMediaGroups = @(Get-PurviewRemovableMediaGroup -TenantId $TenantId)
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
    $response | Add-Member -NotePropertyName RawPolicyConfig -NotePropertyValue $state.Record -Force

    return $response
}
