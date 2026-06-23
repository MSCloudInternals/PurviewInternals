function Get-PurviewEndpointDlpEvidenceCollectionSetting {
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
