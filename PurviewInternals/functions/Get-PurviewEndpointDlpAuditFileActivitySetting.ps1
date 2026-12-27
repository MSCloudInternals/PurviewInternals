function Get-PurviewEndpointDlpAuditFileActivitySetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP audit file activity settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpAuditFileActivitySetting | Select-Object Enabled

    Checks whether file activity auditing is enabled on endpoints.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled    = $endpointSettings.AuditFileActivityEnabled
        Description = if ($endpointSettings.AuditFileActivityEnabled) {
            'File activity is always audited for onboarded devices, regardless of whether they are included in an active policy.'
        }
        else {
            'File activity is audited for onboarded devices only when they are included in an active policy.'
        }
        RawSetting = @($endpointSettings.SettingsByName['AuditFileActivity'])[0]
    }
}
