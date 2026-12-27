function Get-PurviewEndpointDlpEvidenceCollectionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP evidence collection settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpEvidenceCollectionSetting

    Returns the current Endpoint DLP evidence collection setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled          = $endpointSettings.EvidenceCollectionEnabled
        RetentionDays    = $endpointSettings.EvidenceRetentionInDays
        StoreType        = $endpointSettings.EvidenceStoreType
        StorageAccounts  = @($endpointSettings.EvidenceStorageAccounts)
        Description      = if ($endpointSettings.EvidenceCollectionEnabled) {
            'File evidence collection is enabled for endpoint DLP.'
        }
        else {
            'File evidence collection is disabled for endpoint DLP.'
        }
        RawSetting       = @($endpointSettings.SettingsByName['EvidenceStoreSettings'])[0]
    }
}
