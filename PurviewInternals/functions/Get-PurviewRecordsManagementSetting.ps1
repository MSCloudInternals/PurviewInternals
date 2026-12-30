function Get-PurviewRecordsManagementSetting {
    <#
    .SYNOPSIS
    Gets records management settings from Purview.

    .EXAMPLE
    Get-PurviewRecordsManagementSetting | Select-Object EnableRecordVersioning, AllowEditingRecordProperties

    Compares versioning and editing controls for declared records.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPortalRequestHeader -TenantId $TenantId -RefererPath '/settings/application-settings/recordsmanagement' -ClientPage 'settings_appview@scc-runtime'
    $advancedRecordVersioning = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAdvancedRecordVersioningDisabled' -Headers $headers -TenantId $TenantId
    $allowDeleteSharePoint = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAllowKeepLabelDeletionSharePoint' -Headers $headers -TenantId $TenantId
    $allowDeleteOneDrive = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementAllowKeepLabelDeletionOneDrive' -Headers $headers -TenantId $TenantId
    $metadataEditBlocking = Invoke-PurviewRegisteredRoute -Name 'GetRecordsManagementMetadataEditBlockingEnabled' -Headers $headers -TenantId $TenantId

    return [pscustomobject]@{
        EnableRecordVersioning        = $false -eq (ConvertFrom-PurviewBooleanValue $advancedRecordVersioning.value)
        AllowDeletionOnSharePoint     = $true -eq (ConvertFrom-PurviewBooleanValue $allowDeleteSharePoint.value)
        AllowDeletionOnOneDrive       = $true -eq (ConvertFrom-PurviewBooleanValue $allowDeleteOneDrive.value)
        AllowEditingRecordProperties  = $false -eq (ConvertFrom-PurviewBooleanValue $metadataEditBlocking.value)
        Raw                           = [pscustomobject]@{
            AdvancedRecordVersioningDisabled = $advancedRecordVersioning
            AllowKeepLabelDeletionSharePoint = $allowDeleteSharePoint
            AllowKeepLabelDeletionOneDrive   = $allowDeleteOneDrive
            MetadataEditBlockingEnabled      = $metadataEditBlocking
        }
    }
}
