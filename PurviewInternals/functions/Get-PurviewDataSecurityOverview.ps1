function Get-PurviewDataSecurityOverview {
    <#
    .SYNOPSIS
    Gets data security overview from Purview.

    .EXAMPLE
    Get-PurviewDataSecurityOverview | Select-Object ScanStatus, TotalNotProtectedItemCount

    Shows scan progress alongside the number of unprotected items.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $overallProtectionStatus = Invoke-PurviewRegisteredRoute -Name 'GetOverallProtectionStatus' -TenantId $TenantId -Headers (Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId -IncludeAcceptedStatusCode)
    $scanStatus = Invoke-PurviewRegisteredRoute -Name 'GetHomeScanStatusAggregate' -TenantId $TenantId -Headers (Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId -Accept 'application/json;odata.metadata=none')
    $sensitiveInformationTypeWorkloads = Invoke-PurviewRegisteredRoute -Name 'GetHomeSensitiveInformationTypeWorkloadAggregate' -TenantId $TenantId -Headers (Get-PurviewPageHeader -Page 'Home' -TenantId $TenantId -Accept 'application/json;odata.metadata=none')

    $clouds = @($overallProtectionStatus.Clouds)
    $scanStatusRecords = @($scanStatus.Records)
    $sensitiveInformationTypeWorkloadRecords = @($sensitiveInformationTypeWorkloads.Records | Sort-Object Count -Descending)

    return [pscustomobject]@{
        Clouds                           = $clouds
        TotalNotProtectedItemCount       = @($clouds | Measure-Object -Property NotProtectedItemCount -Sum)[0].Sum
        ScanStatus                       = $scanStatusRecords
        FullyScannedWorkloads            = @($scanStatusRecords | Where-Object Name -eq 'Fully')
        SensitiveInformationTypeWorkloads = $sensitiveInformationTypeWorkloadRecords
        TopSensitiveInformationWorkloads = @($sensitiveInformationTypeWorkloadRecords | Select-Object -First 5)
        SnapshotTimestamps               = [pscustomobject]@{
            ScanStatus                 = @($scanStatus.SnapshotTimeStamps)
            SensitiveInformationTypes  = @($sensitiveInformationTypeWorkloads.SnapshotTimeStamps)
        }
        Raw                              = [pscustomobject]@{
            OverallProtectionStatus             = $overallProtectionStatus
            ScanStatus                          = $scanStatus
            SensitiveInformationTypeByWorkload  = $sensitiveInformationTypeWorkloads
        }
    }
}
