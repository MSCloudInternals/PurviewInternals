function Get-PurviewEndpointDlpEvidenceCollectionSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP evidence collection settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpEvidenceCollectionSetting | Select-Object Enabled, RetentionDays, StoreType

    Reviews evidence retention without displaying storage account details.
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
        Description      = if ($null -eq $endpointSettings.EvidenceCollectionEnabled) {
            'File evidence collection status is unknown for endpoint DLP.'
        }
        elseif ($endpointSettings.EvidenceCollectionEnabled) {
            'File evidence collection is enabled for endpoint DLP.'
        }
        else {
            'File evidence collection is disabled for endpoint DLP.'
        }
        RawSetting       = @($endpointSettings.SettingsByName['EvidenceStoreSettings'])[0]
    }
}
