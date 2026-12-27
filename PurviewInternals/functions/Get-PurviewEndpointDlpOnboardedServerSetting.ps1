function Get-PurviewEndpointDlpOnboardedServerSetting {
    <#
    .SYNOPSIS
    Gets Endpoint DLP onboarded server settings from Purview.

    .EXAMPLE
    Get-PurviewEndpointDlpOnboardedServerSetting

    Returns the current Endpoint DLP onboarded server setting for the connected tenant.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$TenantId
    )

    $endpointSettings = Get-PurviewEndpointDlpSetting -TenantId $TenantId

    return [pscustomobject][ordered]@{
        Enabled    = $endpointSettings.OnboardedServerSupportEnabled
        Description = if ($endpointSettings.OnboardedServerSupportEnabled) {
            'Endpoint DLP is enabled for all servers that are onboarded in your organization.'
        }
        else {
            'Endpoint DLP is disabled for onboarded servers in your organization.'
        }
        RawSetting = @($endpointSettings.SettingsByName['serverDlpEnabled'])[0]
    }
}
