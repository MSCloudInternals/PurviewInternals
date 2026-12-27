function Get-PurviewCommunicationComplianceOverview {
    <#
    .SYNOPSIS
    Gets Communication Compliance overview from Purview.

    .EXAMPLE
    Get-PurviewCommunicationComplianceOverview | Select-Object PolicyCount, CustomPolicyCount, NoticeTemplateCount

    Compares policy and notice template counts in the returned collections.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [string]$TenantId
    )

    $serviceSetting = Get-PurviewCommunicationComplianceServiceSetting -TenantId $TenantId
    $policies = @(Get-PurviewCommunicationCompliancePolicy -TenantId $TenantId)
    $noticeTemplates = @(Get-PurviewCommunicationComplianceNoticeTemplate -TenantId $TenantId)
    $settings = @(Get-PurviewCommunicationComplianceSetting -TenantId $TenantId)
    $capability = Test-PurviewCommunicationComplianceCapability -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Id                  = $serviceSetting.Id
        IsMaintenanceMode   = $true -eq (ConvertFrom-PurviewBooleanValue $serviceSetting.IsMaintenanceMode)
        ShouldRedirectToCcs = $true -eq (ConvertFrom-PurviewBooleanValue $serviceSetting.ShouldRedirectToCcs)
        PolicyCount         = $policies.Count
        SystemPolicyCount   = @($policies | Where-Object IsSystemPolicy).Count
        CustomPolicyCount   = @($policies | Where-Object { $false -eq $_.IsSystemPolicy }).Count
        NoticeTemplateCount = $noticeTemplates.Count
        SettingCount        = $settings.Count
        SettingTypes        = @($settings | ForEach-Object { [string]$_.SettingType } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        Policies            = $policies
        NoticeTemplates     = $noticeTemplates
        Settings            = $settings
        Capability          = $capability
        ServiceSetting      = $serviceSetting
    }
}
