function Get-PurviewOcrSetting {
    <#
    .SYNOPSIS
    Gets OCR settings from Purview.

    .EXAMPLE
    Get-PurviewOcrSetting | Select-Object IsEnabled, IsUsageBlocked, UsageBlockageReason

    Checks whether optical character recognition is enabled and whether usage is blocked.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $headers = Get-PurviewPageHeader -Page 'Ocr' -TenantId $TenantId
    $response = Invoke-PurviewRegisteredRoute -Name 'GetPurviewOcrConfiguration' -Headers $headers -TenantId $TenantId

    if ($response.ErrorData.ErrorMessage) {
        throw "OCR settings are unavailable. $($response.ErrorData.ErrorMessage)"
    }

    $setting = @($response.ResultData)[0]
    if ($null -eq $setting) {
        return $null
    }

    return [pscustomobject][ordered]@{
        Mode                   = [string]$setting.Mode
        OcrMode                = [string]$setting.OcrMode
        IsEnabled              = $true -eq (ConvertFrom-PurviewBooleanValue $setting.Enabled)
        IsUsageBlocked         = $true -eq (ConvertFrom-PurviewBooleanValue $setting.IsOcrUsageBlocked)
        UsageBlockageReason    = [string]$setting.OcrUsageBlockageReason
        EstimationState        = [string]$setting.OcrEstimationState
        DistributionStatus     = [string]$setting.DistributionStatus
        DistributionSyncStatus = [string]$setting.DistributionSyncStatus
        PolicyCategory         = [string]$setting.PolicyCategory
        Workload               = [string]$setting.Workload
        Raw                    = $setting
    }
}
