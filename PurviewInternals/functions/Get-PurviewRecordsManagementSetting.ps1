function Get-PurviewRecordsManagementSetting {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewSpoPolicyHeader -TenantId $TenantId -RefererPath '/settings/application-settings/recordsmanagement'
    $advancedRecordVersioning = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAdvancedRecordVersioningDisabled' -Headers $headers -TenantId $TenantId
    $allowDeleteSharePoint = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAllowKeepLabelDeletionSharePoint' -Headers $headers -TenantId $TenantId
    $allowDeleteOneDrive = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAllowKeepLabelDeletionOneDrive' -Headers $headers -TenantId $TenantId
    $metadataEditBlocking = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementMetadataEditBlockingEnabled' -Headers $headers -TenantId $TenantId

    return [pscustomobject]@{
        EnableRecordVersioning        = -not [bool]$advancedRecordVersioning.value
        AllowDeletionOnSharePoint     = [bool]$allowDeleteSharePoint.value
        AllowDeletionOnOneDrive       = [bool]$allowDeleteOneDrive.value
        AllowEditingRecordProperties  = -not [bool]$metadataEditBlocking.value
        Raw                           = [pscustomobject]@{
            AdvancedRecordVersioningDisabled = $advancedRecordVersioning
            AllowKeepLabelDeletionSharePoint = $allowDeleteSharePoint
            AllowKeepLabelDeletionOneDrive   = $allowDeleteOneDrive
            MetadataEditBlockingEnabled      = $metadataEditBlocking
        }
    }
}
